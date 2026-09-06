# How the engine works, and why

This is the "why" document. It explains the real shape of the LocalPipe API, the specific
places a naive integration silently drops records, and the design decisions in
[`engine/lp.py`](../../engine/lp.py) that exist to prevent each one.

If you only want to run jobs, read [the job spec reference](../reference/job-spec.md) instead.
Read this when you want to understand the machine, extend it, or write your own client against
the same API without repeating mistakes that have already been made and paid for.

Everything below references actual function names in `engine/lp.py` so you can navigate the
source alongside it.

---

## The API is a five-stage asynchronous chain

The single most useful thing to internalize is that a LocalPipe lead list is not one request.
It is a chain of five distinct stages, four of which are asynchronous, and each of which is a
place where records can quietly go missing.

```mermaid
flowchart TD
    A["POST /maps-search<br/>batched: 5 queries x 25 locations<br/>returns task_id"] --> B
    B["GET /get-scrape-results<br/>poll until status is terminal<br/>no timeout, ever"] --> C
    C["GET /get-scrape-results<br/>paginate every offset<br/>until has_more is false"] --> D
    D["dedupe + post_filters<br/>local, before any credit is spent"] --> E
    E["POST /enrich<br/>FAN OUT: one call per lead<br/>throttled, 429-retried<br/>returns job_id"] --> F
    F["GET /get-job-results<br/>poll every job_id to terminal"] --> G
    G["merge to results.csv<br/>blank out 'not found'"]

    A -.->|"records lost if you<br/>loop cities instead of<br/>batching arrays"| X["DATA LOSS"]
    B -.->|"records lost if the poll<br/>times out or the shell dies"| X
    C -.->|"records lost if you stop<br/>at the first page"| X
    E -.->|"records lost on every<br/>un-retried 429"| X
    F -.->|"records lost if you stop<br/>polling before terminal"| X
```

Stage one narrows to one shape (a handful of batched requests). Stage five fans back out to
one request per lead. That asymmetry — a few requests in, thousands out — is what makes the
rate limiter, the retry policy and the count assertion load-bearing rather than decorative.

The corresponding functions:

| Stage | Function in `engine/lp.py` | Endpoint |
|---|---|---|
| Submit search | `phase_search` | `POST /maps-search` |
| Poll + paginate | `phase_scrape_poll` | `GET /get-scrape-results` |
| Ingest a CSV instead | `phase_ingest_csv` | none — local file |
| Filter before spending | `apply_post_filters` | none — local |
| Fan out enrichment | `phase_enrich_submit` | `POST /enrich` |
| Poll enrichment | `phase_enrich_poll` | `GET /get-job-results` |
| Merge and write CSV | `phase_output` | none — local |

`execute` is the state machine that walks these in order. It reads `run.state["phase"]` and
dispatches, which is the same code path `run` and `resume` both take — there is no separate
resume logic to drift out of sync.

---

## The constraint that matters most: one detached process owns the whole chain

Every other decision in this engine is downstream of one fact.

**An agent tool call has a timeout. The LocalPipe job does not.**

Consider the naive agent integration, which is what most people build first. The agent calls
the API from a tool call, gets a `task_id`, and then loops — poll, sleep, poll, sleep — inside
that same tool call. Twelve minutes later the harness kills the tool call for exceeding its
timeout.

Here is what has actually happened at that moment:

- The scrape job is still running server-side. It will finish.
- The enrichment jobs, if any were submitted, are queued and will complete.
- **Credits are charged when the data is found, not when you collect it.**
- The `task_id` and `job_id` values existed only in the killed tool call's context.
- Nobody ever calls `/get-scrape-results` or `/get-job-results` for them again.

The user paid in full and received nothing. There is no error, no failed status, no red flag in
the dashboard — from the server's point of view the run was a complete success that the client
simply never picked up. This is the failure mode LocalPipe's own agent guidance calls out
explicitly, and it is the reason the module docstring of `lp.py` says the long waits live
inside *this* process and never inside an agent tool call.

The fix is structural, not a longer timeout. `detach` (line ~1137) spawns the runner with
`start_new_session=True`, redirects stdout and stderr into `run.log`, writes the child PID to
`run.pid`, and returns immediately. The parent — your shell, or the agent's tool call — exits in
under a second. The child is orphaned to init and survives the shell closing, the agent's turn
ending, the terminal window being shut, and the SSH session dropping.

```bash
python3 engine/lp.py run jobs/my-list.json --detach
# detached pid=48210
# run_dir=/…/runs/my-list-20260819-141902
```

Observation is then decoupled from execution. `cmd_status` reads `state.json` and the tail of
`run.log` off disk and exits in milliseconds. An agent can call it once a minute for half an
hour without ever holding a connection open.

Note the small detail in `Run.__init__`: it compares the inode of stdout against the inode of
`run.log` and sets `self._echo` accordingly. When detached, stdout *is* `run.log`, so echoing
would write every line twice. When run in the foreground you see the log live. Same code, both
modes, no flag.

**If you write your own client, this is the one thing to copy.** Anything that submits work to
a metered async API from inside a context that can be killed on a timer is a machine for
converting money into nothing.

---

## Why the poll loops have no timeout

A timeout on a poll loop is the same bug wearing a different hat. If your client gives up after
N minutes, the server does not give up with it — you have just paid for a job you abandoned.

LocalPipe jobs never expire server-side, and they can legitimately sit in a fair-share queue for
a long time before they start. A run that has produced no movement in twenty minutes is often
completely healthy.

So both loops exit on terminal status and on nothing else. `phase_scrape_poll` classifies each
response against four sets defined at the top of the file:

```python
SCRAPE_TERMINAL_OK  = {"success", "done", "completed"}
SCRAPE_TERMINAL_BAD = {"failed", "error", "cancelled", "canceled"}
IN_FLIGHT           = {"pending", "processing", "queued", "running",
                       "in_progress", "interrupted"}
```

Anything in `IN_FLIGHT` means "legitimately still working" — wait forever. `STALL_WARN_SECONDS`
(1200) does not terminate anything; it only writes a log line so a human reading `status` can
tell the difference between a stalled process and a patient one:

```
...still waiting on 3 task(s) after 20+ min (fair-share queue; jobs never expire server-side — holding)
```

There is exactly one escape hatch, and it is deliberately narrow. A status that is neither
terminal nor recognized as in-flight — `not_found`, an HTTP error surfaced as a pseudo-status by
`get`, or outright garbage — is counted per task or per job. After `MAX_UNRECOGNIZED_POLLS`
(20 consecutive polls) that *single* record is abandoned with a logged reason, and the rest of
the run continues. This is the difference between losing one record to an eventual-consistency
blip and hanging a 10,000-lead run forever on one bad ID. Note that the counter resets to zero
the moment a recognized in-flight status comes back, so a transient blip costs nothing.

---

## A 429 is not a retryable error. It is a dropped record.

This is the most counterintuitive property of the API and the one that costs people the most
data.

In most HTTP APIs a 429 is advisory backpressure: the server saw your request, declined to
process it right now, and expects you to come back. In LocalPipe's enrichment path a 429 means
**the record was never accepted**. No job was created. No `job_id` was returned. No webhook will
ever fire. There will be no trace of it in your dashboard. From the server's perspective that
lead simply does not exist.

The consequence: if your client treats 429 as "log it and move on", the lead is gone with no
error anywhere in the system. You will finish the run, see a plausible-looking CSV, and never
learn that a third of your list was never submitted.

The engine handles this in two layers, both inside `post`:

**Prevention.** `RateLimiter` enforces a global minimum interval between submissions across
every thread in the process. `RATE_LIMIT_PER_MIN` is 900 against a documented hard ceiling of
1000 — the headroom is deliberate, because the ceiling is enforced server-side against a clock
you do not control. `SUBMIT_CONCURRENCY` is 8, but concurrency only affects how requests overlap
in flight; the limiter is what governs the rate. In the 10,027-row bulk enrichment run this repo
measured, 4,613 submissions were accepted at roughly 450 requests per minute with a 100%
acceptance rate and **zero 429s** before the run was deliberately cancelled. The right number of
429s to see is none.

**Recovery.** If one arrives anyway, `post` honors the server's own `retry_after` when present,
falls back to 60 seconds when it isn't, adds a linear per-attempt increment and a random jitter
of up to half a second, and retries up to `MAX_RETRIES` (8) times. The jitter prevents eight
worker threads that all hit the wall at the same moment from synchronizing into a thundering
herd on the way back. A submission that succeeds only after a retry is recorded in the `ERRORS`
counter as `enrich:recovered_after_retry`, so a clean-looking run that quietly needed four
retries still says so at the end.

Polling is exempt. `get` uses the Supabase anon key rather than your API key and is not rate
limited, which is why `POLL_CONCURRENCY` is 24 (and doubled above 2,000 submissions) while
submissions are held to 8.

---

## Batching, and the arithmetic of pairs

`query` and `location` on `/maps-search` are **arrays**, capped at 5 queries and 25 locations
per request. Both caps are constants at the top of the file (`MAX_QUERIES_PER_REQUEST`,
`MAX_LOCATIONS_PER_REQUEST`); exceeding either returns a 400.

A single request with 5 queries and 25 locations covers 125 keyword × location pairs. `chunk`
splits each dimension independently and `build_plan` takes the Cartesian product of the chunks,
which is the minimum number of requests that covers every pair:

```python
q_batches = chunk(queries,   MAX_QUERIES_PER_REQUEST)
l_batches = chunk(locations, MAX_LOCATIONS_PER_REQUEST)
requests  = [{"query": qb, "location": lb} for qb in q_batches for lb in l_batches]
```

Seven keywords across sixty cities is 420 pairs. A `for city in cities` loop sends 420 requests
and, at 900 per minute, spends about half a minute doing it while generating 420 opportunities to
hit the rate limit. The engine sends **six**. This is why hard rule 1 in
[`CLAUDE.md`](../../CLAUDE.md) is "never loop cities or keywords."

The arithmetic that surprises people is `limit`. **It is a total cap per `/maps-search` task,
shared across the pairs in that request** — the API returns `limit_scope: "task"`. Because the
engine sends one request per keyword under an integer limit, the sizing formula is
`expected_max = requests × limit`, and locations (batched up to 25 per request, sharing the
budget) do not multiply the ceiling:

| Queries | Locations | `limit` | Requests | Ceiling |
|---|---|---|---|---|
| 1 | 1 | 200 | 1 | 200 leads |
| 3 | 10 | 300 | 3 | 900 leads |
| 5 | 10 | 300 | 5 | 1,500 leads |
| 5 | 25 | `"all"` | 1 | unbounded |

`build_plan` computes `max_leads = requests × limit` and multiplies by `credits_per_lead` to get
`max_credits`, which `print_plan` renders as the `MAX CREDITS` line. Under Find ALL mode
`max_leads` is `None` and the plan honestly prints `unbounded (Find ALL + enrich)` rather than
inventing a number. That is exactly the case where a human should look before launching, and
it is why the agent protocol requires an explicit yes above 1,000 credits.

Run `plan` before every job. It costs nothing, it hits no network, and it is the only place the
ceiling appears before money moves.

---

## Filters: two kinds, and why the distinction saves money

Some filters run on the server and some cannot.

`VALID_FILTERS` — `min_rating`, `max_rating`, `min_reviews`, `max_reviews`, `has_website`,
`has_phone`, `price_level`, `opens_before`, `closes_after`, `radius_km` — are applied by
`/maps-search` itself. Excluded listings never reach you, so they never become enrichment
submissions, so they never cost a credit. These are free and always preferable.

Everything else is client-side. `POST_FILTER_KEYS` — `is_claimed`, `require_phone`,
`exclude_name_contains`, `include_name_contains`, `exclude_categories` — describes fields the API
*returns* but cannot *filter on*. `apply_post_filters` runs them after the scrape and **before**
`phase_enrich_submit`, which is the whole point: a lead excluded at that moment cost you nothing
but a free scrape.

```
post_filter is_claimed=False: 214 of 1,830 kept
post_filters: 1830 -> 214 leads (1616 excluded before spending any credits)
```

The subtle failure this prevents is a filter key that looks valid and isn't. `filters.is_claimed`
is not a server-side filter; passing it there does nothing at all. Silently dropping it would
run a full unfiltered scrape the user never asked for and then bill enrichment on every row of
it. So `load_job` collects every rejected key into `_filter_warnings` and `print_plan` prints
each one with a leading `!`, with a specific redirect when a `post_filters` equivalent exists:

```
! 'is_claimed' is not a server-side filter and was dropped — use post_filters.is_claimed instead
```

Two traps get special handling in `load_job`:

- **`has_phone: false`** is not "listings without a phone." It excludes every listing that *has*
  a phone, which in practice is nearly all of them. The engine strips the key and warns.
- **`has_website: false` combined with `enrich.require_website: true`** is self-annihilating —
  you search for businesses with no website, then discard every lead that has no website. The
  engine detects the contradiction and warns loudly. (See the known-issues note at the end
  regarding the automatic override.)

---

## Resumability: write-ahead to disk, dedupe keys rebuilt from disk

Resumability here is not a convenience feature. It is the mechanism that makes zero
double-billing possible, and it works because of one rule: **every phase writes its result to
disk before the state advances.**

A run directory is the entire durable state:

```
runs/<name>-<stamp>/
  job.json          the resolved spec, written before anything is submitted
  plan.json         the plan, including the credit ceiling that was shown
  run.log           append-only, flushed every line
  state.json        phase + task ids + counters, written atomically
  leads.jsonl       one line per scraped lead, appended as collected
  enrich_jobs.jsonl one line per accepted /enrich submission: job_id + dedupe key
  enriched.jsonl    one line per completed enrichment result
  results.csv       the merged output
  DONE | FAILED     terminal sentinel
  debug_first_scrape_poll.json / debug_first_enrich_poll.json
```

`Run.save` writes `state.json` to a `.tmp` file and then `os.replace`s it, which is atomic on
POSIX. A kill in the middle of a save leaves you with the previous complete state, never a
half-written one. `Run.append` holds a lock, writes one JSON line, and flushes — so a crash
loses at most the record in flight.

The critical design choice is that **resume rebuilds its skip sets by reading those files, not
by trusting a counter.** Each phase begins by reconstructing what already happened:

| Phase | Skip set, rebuilt from disk |
|---|---|
| `phase_search` | `{t["index"] for t in state["scrape_tasks"]}` — already-submitted request indices |
| `phase_scrape_poll` | `{lead_key(l) for l in read_jsonl(leads_path)}` — leads already collected |
| `phase_enrich_submit` | `{r["key"] for r in read_jsonl(jobs_path)}` — leads already submitted |
| `phase_enrich_poll` | `{r["job_id"] for r in read_jsonl(enriched_path)}` — results already collected |

`phase_enrich_submit` then computes `todo = [l for l in leads if lead_key(l) not in already]`
and submits only the gap. Kill the process at lead 4,000 of 10,000 and `resume` submits leads
4,001 onward. It does not resubmit the first 4,000, so you are not billed twice for them.

`lead_key` is what makes those sets meaningful. It prefers Google's `place_id` when present and
falls back to a lowercased `name|full_address` composite. That same key is passed to `/enrich`
as `clay_row_id`, so the identity travels with the record through the API and comes back
attached to the result — which is how `phase_output` rejoins enrichment records to scraped leads
without depending on ordering.

`resume` is safe to run at any time, including on a run that already finished. `cmd_resume`
removes stale `DONE`/`FAILED` sentinels, reloads `job.json`, and re-enters `execute` at the
recorded phase. If nothing is outstanding, every phase finds a full skip set and no-ops.

---

## The count assertion: a tripwire against silent partial success

The most dangerous outcome in this pipeline is not a crash. It is a run that reports success
having submitted 8,700 enrichments for 10,000 leads. The CSV looks fine. The missing 1,300 rows
just have empty owner columns, which is indistinguishable from 1,300 legitimate misses.

So `phase_enrich_submit` ends with an explicit assertion — it re-reads `enrich_jobs.jsonl` from
disk (not an in-memory tally, which could itself be wrong) and compares the line count against
the lead count:

```python
if total_submitted != len(leads):
    run.log(f"ENRICH  !! COUNT MISMATCH: {total_submitted} submitted vs {len(leads)} leads. "
            f"Re-run `resume` to submit the remainder.")
else:
    run.log(f"ENRICH  count assertion OK — {total_submitted} submissions == {len(leads)} leads")
```

If you ever see `!! COUNT MISMATCH`, the run is not complete regardless of what the CSV looks
like. Run `resume` — it will resubmit exactly the gap and nothing else.

Two related honesty mechanisms sit alongside it:

- **Progress reports accepted, not attempted.** The submission loop logs
  `attempted 500/10000  accepted 500`. Logging "submitted 500" while every call is 401ing is a
  lie the log should not be able to tell.
- **`ERRORS` is a live counter.** `note_error` records every non-2xx by endpoint and status, and
  `phase_output` prints the whole profile at the end — or, when it is empty, the explicit
  `ERRORS  none — no 429s, no 5xx, no rejected submissions`. Absence of errors is stated, not
  implied by silence.

---

## Fail fast on 401 and 402

`post` splits HTTP failures into two categories, because retrying only helps one of them.

Transport failures, 500, 502, 503, 504 and 429 are transient. They get exponential backoff
capped at 60 seconds, plus jitter, up to `MAX_RETRIES`.

401 (invalid or inactive key) and 402 (out of credits) are not transient. Retrying a dead key
8 times per lead across 10,000 leads is 80,000 requests that cannot possibly succeed. `post`
raises `AuthError` immediately with a message that names the actual fix.

The interesting part is what `phase_enrich_submit` does with it. The submission workers share a
`threading.Event` called `abort`. The first worker to catch an `AuthError` sets it, logs
`!! FATAL`, and every other worker — including every task still queued in the pool — checks the
event on entry and returns immediately. The fleet stops on the first fatal error rather than
grinding through the remaining leads.

A second circuit breaker catches systemic non-auth failure: if 25 submissions have failed and
zero have been accepted, nothing is reaching the queue and the run aborts with that reason. Both
paths end in the same message, which is the one that actually matters to the user:

> Nothing was queued, so no credits were spent. Fix the cause and run `resume …` — it resubmits
> only the gap.

`cmd_check` (aliased as both `check` and `doctor`) exists so you can discover a dead key before
a run rather than during one. Its authentication probe is a `POST /cancel-enrich-job` against a
nil UUID: a real authenticated call that returns 200 with `not_found`, 401 if the key is bad, or
402 if the balance is empty — and cannot spend a credit under any outcome.

---

## `"not found"` is a string, and it must never reach your CRM

When enrichment finds nothing, the API does not return `null` or omit the field. It returns the
literal four-word-ish string `"not found"` as the value.

A client that writes response fields straight into a CSV produces a mail-merge that greets
prospects as `not found`. `clean` is three lines and exists solely to prevent that:

```python
def clean(value):
    if value is None:
        return ""
    text = str(value).strip()
    return "" if text.lower() == NOT_FOUND else text
```

Every scraped and enriched field passes through it in `phase_output`, so a miss is an empty
cell. This also makes the hit-rate counters honest — `phase_output` increments
`owner_name`, `owner_email`, `owner_phone` and `business_email` only on a non-empty cleaned
value, so `RESULT` lines count real data rather than sentinel strings.

While you are here, the exact response field names, because guessing them is the single most
common parser bug:

| Correct | Commonly guessed wrong |
|---|---|
| `business_email` | ~~`general_email`~~ |
| `owner_email` | ~~`personal_email`~~ |
| `owner_first_name` | ~~`first_name`~~ |
| `owner_name`, `owner_last_name`, `owner_phone`, `email_provider`, `owner_role`, `decision_maker_title` | |

They are listed in `ENRICH_COLS` (line ~1065). And `dump_debug` writes the first raw response of
each polling phase to `debug_first_scrape_poll.json` and `debug_first_enrich_poll.json`, so when
the API adds or renames a field you have the actual payload on disk instead of a guess.

---

## Cost ceilings are deliberately pessimistic

`CREDITS_PER_EMAIL`, `CREDITS_PER_PHONE` and `CREDITS_PER_GENERAL_EMAIL` carry the published
per-item rates — 2, 10 and 1 respectively, with the Maps scrape free. Override them per-run with
`LOCALPIPE_CREDITS_EMAIL`, `LOCALPIPE_CREDITS_PHONE` and `LOCALPIPE_CREDITS_GENERAL_EMAIL` if
your plan bills differently.

What matters architecturally is that `build_plan` computes a **ceiling**, not an estimate. It
assumes every field you asked for is found on every single lead. Credits are only spent on a
successful find, so real consumption is always lower — on the verified Austin run, roughly 150
credits against a 600-credit ceiling. A cost figure that understates is worse than useless: it
is a number you plan against and then blow through.

The same pessimism applies to `general_email_fallback_only`. In practice a fallback-only general
email is only requested when the owner email misses, so most runs pay it on a minority of leads
— but `build_plan` adds it for every lead, because a ceiling must assume the worst case.

Two things follow. First, `MAX CREDITS` is a ceiling and not a bill; credits are charged only
when data is actually found, and on the measured 200-lead Austin plumbers run only 24% of leads
returned a verified owner email. Second, Google Maps scraping is free on all plans, which is why
[the territory-mapping approach](../how-to/control-costs.md) of scraping wide with enrichment
disabled and enriching later costs nothing to explore.

---

## What this design deliberately does not do

Being honest about the edges is more useful than pretending there aren't any.

- **No webhooks.** The API supports them; the engine polls instead. Webhooks require a public
  endpoint, which is a much larger operational commitment than a laptop running a detached
  Python process. Polling is free and unmetered, so the only cost is latency.
- **No database.** State is JSONL and one JSON file. This makes a run directory trivially
  inspectable, diffable and portable, and it makes `resume` a matter of re-reading files. It
  would not scale to concurrent writers against the same run directory, and it is not intended
  to — one process owns one run.
- **Only the first enrichment record is used.** `phase_output` takes `records[0]` and discards
  the rest. Every observed response returns at most one record per business; if that ever
  changes, this is where the additional records would be dropped.
- **`lead_key` can collide.** When Google returns no `place_id`, the fallback key is
  `name|full_address` lowercased. Two genuinely distinct businesses sharing a name and an
  address string — different suites in one building, say — would dedupe into one. In exchange,
  re-enriching a CSV export that has no place IDs still deduplicates correctly, which is the
  more common case.
- **The 20-poll abandonment is a heuristic.** `MAX_UNRECOGNIZED_POLLS` is a judgment call, not a
  documented API property. It trades a small risk of abandoning a recoverable record against the
  certainty of hanging forever on an unrecoverable one.
- **Cancellation is best-effort by design.** `cmd_cancel` stops what it can and explicitly
  preserves partials — anything already completed stays retrievable with
  `python3 engine/lp.py csv runs/<run>`. It batches `cancel-enrich-job` in groups of 100 because
  the documented maximum of 500 returns HTTP 500 in practice; that is a real API bug found by
  this repo, and the 100-id batch is the workaround, not the ideal.

---

## Writing your own client: the checklist

If you are integrating against the LocalPipe API directly rather than using this engine, these
are the properties that matter, in rough order of how much data each one costs you when missed.

1. **Run the chain in a process that cannot be killed on a timer.** Not in an agent tool call,
   not in a Lambda with a 15-minute ceiling, not in a request handler. The job completes and
   bills whether or not you are still listening.
2. **Never put a timeout on a poll loop.** Exit on terminal status only. Treat unrecognized
   statuses as per-record, not per-run.
3. **Retry every 429.** Assume the record was never accepted, because it wasn't. Throttle below
   the 1000/min ceiling so you rarely need the retry.
4. **Batch the arrays.** 5 queries × 25 locations per `/maps-search`. Never loop cities.
5. **Paginate `/get-scrape-results`** until `pagination.has_more` is false. If the field is
   absent, infer from a full page: `len(rows) >= limit`.
6. **Persist before you advance.** Write each lead and each accepted `job_id` to disk as it
   happens, and rebuild your skip sets from those files on restart.
7. **Assert submissions == leads.** Then say so in the log either way.
8. **Fail fast on 401/402** and stop the whole fleet, not just the current call.
9. **Blank `"not found"`** everywhere, before it reaches a file anyone will send from.
10. **Use the exact field names.** `business_email`, `owner_email`, `owner_first_name`.
11. **Treat `202` as success.** It is the normal accepted-for-processing response.

---

## Related reading

- [Job spec reference](../reference/job-spec.md) — every field and what it does
- [CLI reference](../reference/cli.md) — every command and flag
- [Credits reference](../reference/credits.md) — per-field costs and the conflicting sources
- [How to control costs](../how-to/control-costs.md) — caps, pilots and the credit gate
- [How to enrich a CSV you already have](../how-to/enrich-existing-csv.md) — the source-mode path
- [Troubleshooting](../how-to/troubleshooting.md) — every error message and its fix
- [Compliance and deliverability](compliance.md) — read before you send anything
- [Claude Code for GTM](claude-code-for-gtm.md) — why the agent-native workflow is the point

---

## A guard worth understanding

`load_job` runs two contradiction checks before a job is ever submitted, because both failure
modes cost money before they become visible.

**Unknown filter keys are reported, not swallowed.** Only keys in `VALID_FILTERS` are forwarded to
the API. Anything else — a typo, or a client-side-only field like `is_claimed` — is dropped, and
every dropped key produces a `!` line in the plan block naming it and, where relevant, pointing at
the `post_filters` equivalent. Silently discarding a filter is the expensive kind of bug: the
scrape runs completely unfiltered, returns far more than you asked for, and nothing tells you why.

**`has_website: false` plus `enrich.require_website: true` is self-cancelling.** The first searches
for businesses with no website; the second discards leads with no website. Together they scrape a
full market and then throw all of it away at the enrichment stage. `load_job` detects the pair,
warns, and forces `require_website` to `false` on the merged enrich config that actually runs.

The subtlety in that second guard is which dict gets patched. `enrich` is a merged copy built from
`DEFAULT_ENRICH` plus the caller's overrides, and that copy is what is assigned to `job["enrich"]`
at the end of `load_job`. Writing the correction onto the caller's raw dict instead would be
silently discarded when the merged copy overwrites it — the warning would print and the fix would
not apply. The correction is applied to `enrich`, the merged copy, for exactly this reason.

