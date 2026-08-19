# Troubleshooting

Every failure mode this engine produces, the exact text you will see, and the command that fixes
it. Organized symptom first, because that is what you have when something breaks.

If you are reading this in a hurry, run these two commands before anything else. Together they
answer most questions in under ten seconds.

```bash
python3 engine/lp.py doctor     # setup, key, TLS, connectivity — costs zero credits
python3 engine/lp.py status     # newest run: phase, counts, last 12 log lines
```

`doctor` tells you whether the engine can work at all. `status` tells you what the last run
actually did. Everything below assumes you have run at least one of them.

---

## Setup and authentication

### "No API key"

**Symptom.** Any command that touches the network exits immediately with:

```
No API key. Put LOCALPIPE_API_KEY=... in ./.env or export it in your shell.
```

`doctor` shows it as `  XX api key      not found`.

**Cause.** The engine looks for the key in exactly three places, in this order: the
`LOCALPIPE_API_KEY` environment variable, then `./.env`, then `./engine/.env`. If none of them
has it, it stops rather than sending an unauthenticated request.

The non-obvious version of this failure is that you *did* export the key — in `~/.zshrc` — and it
still is not found. `~/.zshrc` is sourced only for **interactive** shells. A script, a cron job, a
detached run, or a tool call from an agent all run non-interactively, so the export never
executes and the variable does not exist in that process. The key works when you type commands
yourself and vanishes the moment something automated runs them.

**Fix.** Put the key in `.env`, which every process reads regardless of shell type:

```bash
cp .env.example .env
# then edit .env and replace lp_paste_your_key_here with your real key
python3 engine/lp.py doctor
```

`doctor` reports which source it used, so you can confirm the fix:

```
  OK api key      ...a3f9 (51 chars, from .env) — OK
```

If you would rather keep it in your shell profile, that works too — but export it somewhere a
non-interactive shell reads (`~/.zshenv` rather than `~/.zshrc`), or prefix the command:

```bash
eval "$(grep -h '^export LOCALPIPE_API_KEY=' ~/.zshrc | tail -1)" && python3 engine/lp.py doctor
```

A detached run inherits the environment of the shell that launched it, so the prefix is only
needed at launch. `.env` avoids the whole problem.

### 401 — invalid or deactivated key

**Symptom.** From `doctor`:

```
  XX key valid    HTTP 401 — key is invalid or has been deactivated
```

From a run, the failure surfaces during enrichment and stops it dead:

```
ENRICH  !! FATAL: Invalid or inactive API key — check the key in the LocalPipe dashboard.  (API said: ...)
ENRICH  !! aborting submission — no further calls will be made
FAILED  Invalid or inactive API key — ...  |  0 accepted / 1847 attempted. Nothing was queued,
        so no credits were spent. Fix the cause and run `resume runs/austin-plumbers-20260819-101500`
        — it resubmits only the gap.
```

`status` then shows `phase failed  [FAILED]` and the run directory contains a `FAILED` sentinel
file holding the same message.

**Cause.** The key is wrong, truncated, has stray quotes or whitespace around it, or — the case
that catches people out — it was **valid yesterday and has been deactivated server-side since**.
Keys can be revoked or rotated from the dashboard, and nothing tells your local checkout that it
happened. A key that has worked for weeks can start returning 401 mid-run.

This is why the engine treats 401 as fatal rather than retryable. Retrying cannot fix a dead key,
and a naive integration would grind through ten thousand doomed `/enrich` calls before reporting
anything. The first 401 sets an abort flag that every worker thread checks, so the fleet stops on
the first failure. The count in the error (`0 accepted / 1847 attempted`) tells you exactly how
much got through before the stop.

**Fix.** Generate a fresh key in the [dashboard](https://app.localpipe.io/) under API Keys, put it
in `.env`, confirm with the zero-cost probe, then resume:

```bash
python3 engine/lp.py doctor
python3 engine/lp.py resume runs/<run> --detach
```

`resume` re-reads `enrich_jobs.jsonl` and submits only the leads that never got a `job_id`.
Nothing that already succeeded is submitted twice, and nothing that failed is billed.

The `doctor` key check is worth understanding: it authenticates by asking the API to cancel an
enrichment job id that cannot exist (`00000000-0000-4000-8000-000000000000`). A valid key gets a
200 with a `not_found`, a dead key gets a 401. It proves the key works without spending a credit.

### 402 — out of credits

**Symptom.** From `doctor`:

```
  XX key valid    HTTP 402 — out of credits
```

From a run, the same fatal path as a 401, with a different message:

```
ENRICH  !! FATAL: Out of credits / usage balance depleted — top up to continue.  (API said: ...)
```

**Cause.** The account balance hit zero. Like a 401, this is not retryable, so the engine aborts
the whole submission fleet rather than continuing.

**Fix.** Top up at [localpipe.io](https://www.localpipe.io), then resume the run. Everything
already enriched is on disk and is not re-submitted:

```bash
python3 engine/lp.py resume runs/<run> --detach
```

To avoid hitting this mid-run, read the `MAX CREDITS` line in the plan block before launching and
set `enrich.max_leads` as a hard cap. See [control-costs.md](control-costs.md) and
[../reference/credits.md](../reference/credits.md).

### SSL: CERTIFICATE_VERIFY_FAILED

**Symptom.** `doctor` cannot reach the API:

```
  XX api reach    transport error: {"error": "transport", "message": "<urlopen error [SSL:
  CERTIFICATE_VERIFY_FAILED] certificate verify failed: unable to get local issuer certificate
  (_ssl.c:1006)>"}
```

Inside a run, transport errors are retried before they are fatal, so you see a stack of these and
then a failure:

```
  HTTP 0 on maps-search — retry 1/8 in 1s
  HTTP 0 on maps-search — retry 2/8 in 2s
FAILED  maps-search: exhausted 8 retries (last status 0)
```

**Cause.** This is almost always a macOS python.org framework install whose CA bundle was never
linked. Apple ships no OpenSSL CA file for that build; the installer includes a script to install
one, and most people never run it. Homebrew and system Python are usually fine.

The engine already tries to route around it. `_ssl_context()` checks whether the default context
loaded any CA certificates and, if it loaded zero, rebuilds the context against `certifi`'s
bundle. Verification is never disabled — an API key travels over this connection — so if neither
the system store nor `certifi` is available, the connection fails rather than falling back to
plaintext trust.

`doctor` tells you which path is in use:

```
  OK tls          verified via system store      # healthy system trust store
  OK tls          verified via certifi bundle    # empty system store, certifi picked up the slack
```

**Fix.** Either install the certificates Python shipped for you, or install `certifi` so the
engine's fallback has something to use.

```bash
# 1. The proper fix on a python.org install — adjust the version to match yours
/Applications/Python\ 3.12/Install\ Certificates.command

# 2. Or give the fallback a bundle
python3 -m pip install --upgrade certifi

# 3. Confirm the store is no longer empty (x509_ca should be well above 0)
python3 -c "import ssl; print(ssl.create_default_context().cert_store_stats())"

python3 engine/lp.py doctor
```

If `x509_ca` is `0` and `certifi` is not installed, you will keep seeing this. Both fixes are
one-time.

### Cannot reach the API at all

**Symptom.** `doctor` reports `XX api reach    transport error:` with a DNS, timeout or connection
refused message rather than an SSL one.

**Cause.** Network, VPN, corporate proxy or firewall. The engine talks to one host only, printed
by `doctor` on the same line.

**Fix.** Check the network path to that host, then re-run `doctor`. If you are behind a proxy that
terminates TLS, its root certificate has to be in your system store — see the SSL section above.

---

## Problems the plan catches before you spend anything

Always run `plan` first. It costs nothing, hits no billable endpoint, and every problem in this
section is visible in its output.

```bash
python3 engine/lp.py plan jobs/<slug>.json
```

### `! low confidence` on a category

**Symptom.**

```
  CATEGORIES   ['plumbing service']
    ! low confidence: 'plumbers' -> 'plumbing service' (confidence 0.84); alternatives: ['plumber', ...]
```

**Cause.** `/maps-search` matches your query against Google's official category list. On an exact
match it filters results to that category alone; on a near miss you get a different, usually
broader, category. The resolver flags anything scoring below 0.90 because that is where "plumber"
turns into "plumbing" and starts returning hardware stores and supply houses.

**Fix.** Inspect the candidates and pick deliberately. `resolve` prints `OK` or `??` per term:

```bash
python3 engine/categories.py resolve "plumbers" "med spa"
python3 engine/categories.py grep "plumb"          # every category containing the substring
python3 engine/categories.py expand "restaurant"   # every subcategory under a broad term
```

Then either put the exact category string in `search.queries`, or set
`"resolve_categories": false` to pass your wording through verbatim. Never launch a large run on a
low-confidence match — the wrong category wastes the entire scrape and every credit spent
enriching it.

### A filter silently did nothing

**Symptom.**

```
  FILTERS      {'has_website': False}
    ! 'is_claimed' is not a server-side filter and was dropped — use post_filters.is_claimed instead
    ! 'foo' is not a server-side filter and was dropped (valid: closes_after, has_phone,
      has_website, max_rating, max_reviews, min_rating, min_reviews, opens_before, price_level,
      radius_km)
```

**Cause.** The API accepts a fixed set of server-side filter keys. Anything else in
`search.filters` is not an error — it is simply ignored, which means you run a **full unfiltered
scrape you did not ask for** and pay to enrich every row of it. The engine now drops unknown keys
loudly instead of passing them through and hoping.

`is_claimed` is the one that bites hardest, because it looks like it should work and reads
naturally in a spec. It is not a server-side filter. The engine applies it client-side instead,
after the scrape and before enrichment, so it still saves you the credits.

**Fix.** Move client-side keys into `post_filters`:

```jsonc
{
  "search": { "filters": { "min_rating": 4.0 } },
  "post_filters": {
    "is_claimed": false,
    "require_phone": true,
    "exclude_name_contains": ["Roto-Rooter", "Mr. Rooter"]
  }
}
```

| Where it goes | Keys |
|---|---|
| `search.filters` (server-side, free) | `min_rating`, `max_rating`, `min_reviews`, `max_reviews`, `has_website`, `has_phone`, `price_level`, `opens_before`, `closes_after`, `radius_km` |
| `post_filters` (client-side, pre-enrichment) | `is_claimed`, `require_phone`, `exclude_name_contains`, `include_name_contains`, `exclude_categories` |

`radius_km` applies only to ZIP and postcode locations, accepts 5 to 80, and defaults to 25.
Setting it alongside city names does nothing useful. Full field list:
[../reference/job-spec.md](../reference/job-spec.md).

### `has_phone: false` was removed from your job

**Symptom.**

```
    ! has_phone:false excludes every listing WITH a phone — dropped
```

**Cause.** The filter reads as "I do not care about phones". It actually means "return only
listings that have no phone number", which excludes almost every real business. People set it
trying to say "phones optional" and get a near-empty result set.

**Fix.** Nothing to do — the engine strips it and tells you. If you genuinely want businesses with
no phone listed, that is what the filter does, and you can confirm you meant it. If you want to
*require* a phone, use `post_filters.require_phone: true` instead.

### `has_website: false` plus `require_website: true`

**Symptom.**

```
    ! has_website:false + enrich.require_website:true would discard EVERY lead — forcing require_website:false
```

**Cause.** A direct contradiction. The scrape is told to return only businesses without a website;
enrichment is then told to skip any lead without a website. You pay for the scrape and enrich
zero rows. This is easy to write by accident when adapting the no-website web-design play from a
spec that had `require_website` turned on for yield.

**Fix — important.** Do not rely on the auto-correction. The warning is printed, but in the
current engine build the forced value does not survive into the enrichment config, so the run
will still drop every lead at the enrich step with:

```
ENRICH  require_website=true dropped 1204 lead(s) without a site
```

If you see this warning in the plan block, edit the job spec yourself and set
`"require_website": false`, then re-plan. This is tracked as an engine bug; the safe habit is to
treat any `!` line in the plan block as something you fix in the spec rather than something the
engine will clean up for you.

### `Job needs search.queries and search.locations (or source.csv).`

**Cause.** The spec has neither a search block with both arrays populated nor a `source.csv`
path. Both `queries`/`query` and `locations`/`location` are accepted, as a string or an array.

**Fix.** Copy a working starter and edit it:

```bash
cat jobs/examples/01-austin-plumbers.json
python3 engine/lp.py plan jobs/examples/01-austin-plumbers.json
```

### `source.csv not found: ...`

**Cause.** The path in `source.csv` does not exist. `~` is expanded; relative paths resolve
against your current working directory, not the repo root.

**Fix.** Use a path you can `ls`, and confirm the column mapping in the plan block before running.
See [enrich-existing-csv.md](enrich-existing-csv.md).

---

## Runs that look stuck

### Queued for 20+ minutes with no leads yet

**Symptom.** `status` sits on `phase scrape_poll`, and `run.log` shows either repeated progress
lines or, after twenty minutes without movement:

```
  ...still waiting on 3 task(s) after 20+ min (fair-share queue; jobs never expire server-side — holding)
```

**Cause.** This is normal, not a hang. LocalPipe runs a fair-share queue: large jobs and busy
periods push your task back. In the reference production run, a 200-lead Austin scrape took about
27 minutes end to end, of which roughly 14 minutes was the Maps scrape alone. Bigger sweeps take
proportionally longer.

**Fix.** Nothing. Keep polling. The engine never puts a timeout on a poll loop, because jobs do
not expire server-side and abandoning one loses work that is still coming.

```bash
python3 engine/lp.py status
```

The equivalent message on the enrichment side is:

```
  ...no movement in 20+ min. Jobs never expire server-side — holding.
```

Both lines are informational. They repeat at most once every twenty minutes so the log does not
fill up.

### The run is detached and I closed my laptop

**Symptom.** You launched with `--detach`, closed the lid or the terminal, and now you do not know
whether anything survived.

**Cause.** A detached run is started with `start_new_session=True`, so it is not killed when your
shell exits. Sleeping the machine suspends it; the process resumes when the machine wakes. A hard
shutdown, a crash, or an explicit kill ends it — but every phase writes to disk before advancing,
so nothing is lost beyond the in-flight call.

**Fix.** Check, then resume if needed. `resume` is safe to run on a healthy run and safe to run
twice.

```bash
python3 engine/lp.py status                      # newest run
cat runs/<run>/run.pid                           # the detached pid
ps -p "$(cat runs/<run>/run.pid)"                # is it alive?
python3 engine/lp.py resume runs/<run> --detach  # restart from the last completed phase
```

What `resume` reuses, by phase:

| Phase it died in | What resume skips | What it redoes |
|---|---|---|
| `search` | Every `/maps-search` already submitted (task ids are in `state.json`) | Only the un-submitted batches |
| `scrape_poll` | Leads already written to `leads.jsonl` | Polls the tasks not yet marked `collected` |
| `enrich_submit` | Every lead already in `enrich_jobs.jsonl` | Submits only the gap — no double billing |
| `enrich_poll` | Every job already in `enriched.jsonl` | Polls the rest |
| `output` | Nothing | Rewrites `results.csv` |

### `status` says `[running]` but nothing is happening

**Symptom.** `phase done  [running]`, no new log lines, no live process.

**Cause.** This happens if you run `resume` on a run that had already finished. `resume` deletes
the `DONE` sentinel before re-executing, but a run whose phase is already `done` has no phase left
to execute, so it exits immediately without writing the sentinel back. The run is complete; only
the marker is missing.

**Fix.** Re-emit the CSV. `csv` re-runs the output phase from what is on disk, recomputes the
stats and rewrites `DONE`:

```bash
python3 engine/lp.py csv runs/<run>
python3 engine/lp.py status runs/<run>
```

More generally: only run `resume` on a run whose `status` shows `[FAILED]` or a stalled
`[running]`, never on one that already shows `[DONE]`.

### Everything is failing at once

**Symptom.**

```
ENRICH  !! aborting — 25 consecutive failures, 0 accepted. Nothing is reaching the queue.
```

**Cause.** Twenty-five submissions failed with nothing succeeding, which means the problem is
systemic rather than per-lead — a dead key, a network partition, an API outage. Grinding through
the remaining thousands would tell you nothing new and delay the report.

**Fix.** Read the first failures, fix the cause, resume:

```bash
python3 -m json.tool runs/<run>/enrich_failures.jsonl | head -40
python3 engine/lp.py doctor
python3 engine/lp.py resume runs/<run> --detach
```

### 429s in the log

**Symptom.**

```
  429 rate limit — retry 1/8 in 60s
```

**Cause.** You hit the rate limit. The engine throttles all submissions to 460 requests per minute
against a 500 ceiling, so this should be rare, but a shared account running two jobs at once can
still trip it.

**Fix.** Nothing — but do not bypass the retry. A 429 means the record was **not accepted**: no
job, no webhook, no trace in your dashboard. Silently dropping them is how integrations lose 30 to
50 percent of a large run. The engine retries with backoff and records the recovery in
`state.json` under `api_errors` as `enrich:recovered_after_retry`. A 10,027-row bulk enrichment
sustained roughly 450 requests per minute with zero 429s, so the throttle is set about right.

---

## Results that look wrong

### Zero leads

**Symptom.**

```
POLL    complete — 0 unique lead(s) collected (API reported 0 across tasks, pre-dedupe)
RESULT  0 leads | 0 owner names | 0 owner emails | 0 phones | 0 business emails
```

`results.csv` contains a header row and nothing else.

**Cause, most likely first.**

| Cause | Tell |
|---|---|
| Over-filtering | `min_rating` plus `min_reviews` plus `has_website` compound fast; each is an AND |
| Wrong category | A low-confidence resolve sent you to a category with no local listings |
| Location string the geocoder cannot place | A misspelled city, or a ZIP with a tight `radius_km` |
| `relevance_filter` set to `strict` | Applied at read time; it can discard most of a broad-term result set |
| A post-filter ate everything | Look for `post_filter ... : 0 of 314 kept` in `run.log` |

**Fix.** Loosen one thing at a time and re-plan. Start by removing every filter and confirming you
get leads at all:

```bash
python3 engine/categories.py resolve "<your term>"
python3 engine/lp.py plan jobs/<slug>.json
grep post_filter runs/<run>/run.log
```

Scraping is free on all plans, so re-running a scrape to test a filter costs nothing. Set
`enrich.enabled: false` while you are calibrating, then turn it on once the lead count looks
right.

### Far fewer leads than the plan predicted

**Cause.** `MAX LEADS` in the plan block is a ceiling: `pairs × limit`. It assumes every keyword ×
location pair returns a full page, which almost never happens — there are not 300 med spas in
every suburb. Dedupe then removes overlap between neighbouring locations, which is real and often
substantial in a metro sweep.

`run.log` shows both numbers so you can see the gap:

```
  task abc123: DONE  total_results=412 new_after_dedupe=257
POLL    complete — 257 unique lead(s) collected (API reported 412 across tasks, pre-dedupe)
```

**Fix.** Nothing is wrong. If you want more coverage, add locations rather than raising `limit` —
coverage in a metro comes from listing the suburbs, not from a bigger cap on the central city.

### `!! COUNT MISMATCH`

**Symptom.**

```
ENRICH  !! COUNT MISMATCH: 1832 submitted vs 1847 leads. Re-run `resume` to submit the remainder.
```

**Cause.** Fewer `/enrich` calls were accepted than there were leads to enrich. Fifteen businesses
in that example will come back blank not because no data exists but because they were never
asked about. This is the single most dangerous failure mode in the pipeline, because without the
assertion the run looks entirely successful — a CSV is produced, the hit rates are merely a little
lower than they should be, and nothing tells you rows are missing.

Individual causes are recorded in `runs/<run>/enrich_failures.jsonl`: a response with no `job_id`,
a transport error that exhausted its retries, or a rejection the retry loop could not clear.

**Fix.** Fill the gap, then re-emit the CSV.

```bash
python3 -m json.tool runs/<run>/enrich_failures.jsonl | head -40   # why they failed
python3 engine/lp.py resume runs/<run> --detach
```

`resume` re-enters the submit phase only if that is where the run stopped. If the run continued
past it and reached `phase done`, resume has nothing to re-enter and will not fill the gap on its
own. In that case, point the phase back at submission first:

```bash
python3 - <<'PY'
import json
p = "runs/<run>/state.json"
s = json.load(open(p))
s["phase"] = "enrich_submit"
json.dump(s, open(p, "w"), indent=2)
print("phase reset to enrich_submit")
PY
python3 engine/lp.py resume runs/<run> --detach
```

Re-submission is safe: `enrich_jobs.jsonl` is keyed per lead, so only leads with no accepted
`job_id` are sent again, and nothing already billed is billed twice.

Never report a run with a count mismatch as complete.

### `! CAPPED at N of M leads`

**Symptom.**

```
ENRICH  ! CAPPED at 500 of 1847 leads by enrich.max_leads — 1347 lead(s) NOT enriched
```

**Cause.** Your own budget cap did exactly what it was set to do. This is a deliberate loud log
line rather than a silent truncation.

**Fix.** If the cap was intentional, nothing. If you want the rest, raise or remove
`enrich.max_leads` in the job spec and re-run — but note that a fresh `run` starts a new run
directory and re-scrapes. To extend the same run instead, raise the cap in `runs/<run>/job.json`,
reset `state.json` to `enrich_submit` as shown above, and resume; the leads are already on disk,
so only the additional enrichments are billed.

### Low owner-email hit rate

**Symptom.** Owner names look healthy, verified owner emails do not. `preview_csv.py` shows the
split clearly:

```bash
python3 scripts/preview_csv.py runs/<run>/results.csv
```

**Cause.** This is a property of the vertical, not a bug. Owner identification comes from Google
Maps, business websites, Facebook, Instagram, BBB and Secretary of State filings; the owner's
personal email only exists to be found if the owner has some findable web presence. Home services
skew toward business emails, professional services skew toward owner emails.

For calibration, the one measured production run in this repo — 200 Austin plumbers, websites
required — came back like this:

| | Found | Rate |
|---|---|---|
| Owner names | 148 / 200 | 74% |
| Verified owner emails | 48 / 200 | 24% |
| Business emails | 54 / 200 | 27% |
| Any email | 102 / 200 | 51% |

LocalPipe reports platform-wide rates of 75% owner name, 60% combined email and 20% owner phone,
with a sub-1% bounce rate. Treat those as the vendor's figures across all verticals, not as a
promise for yours. A single-vertical run can land well under them.

**What actually helps.**

| Change | Effect |
|---|---|
| `"want_general_email": true` with `"general_email_fallback_only": true` | Adds a business email only where no owner email was found. One extra credit, and it roughly doubled total email coverage in the run above. |
| `search.filters.has_website: true` | A business with a website is far more enrichable. Raises the rate; shrinks the list. |
| `enrich.require_website: true` | Skips no-website leads entirely, so you stop paying for the least enrichable rows. |
| `decision_maker_title` | For multi-partner practices, asking for "Practice Manager" or "Office Manager" can beat asking for an owner who does not personally appear anywhere. |

**What does not help.** Re-running the same leads. The data either exists in the sources or it
does not, and a second pass bills you again for the same misses.

Before you send anything, remember that `owner_email` results are verified and `business_email`
results are **not** on credit-based plans. `preview_csv.py` prints that split under
SEND-READINESS. See [../explanation/compliance.md](../explanation/compliance.md).

### The literal string "not found" in a cell

**Symptom.** `preview_csv.py` prints:

```
  !! 3 cell(s) contain the literal string 'not found' — do not import
```

**Cause.** `"not found"` is the API's literal negative-result sentinel. The engine converts it to
an empty cell on the way into `results.csv`, so this tripwire should never fire. If it does, the
CSV was produced by something other than this engine, or a field arrived with different casing or
padding than expected.

**Fix.** Do not import the file. Re-emit it from the raw records, which re-applies the cleaning:

```bash
python3 engine/lp.py csv runs/<run>
python3 scripts/preview_csv.py runs/<run>/results.csv
```

If it still fires, the raw response shape has changed — read `runs/<run>/debug_first_enrich_poll.json`
and report it to dylan@localpipe.io.

### Enrichment columns are empty everywhere

**Cause.** Nearly always a field-name mismatch introduced downstream, not a data problem. The API
returns `business_email`, not `general_email`; `owner_email`, not `personal_email`;
`owner_first_name`, not `first_name`. A parser looking for the wrong names finds nothing and
reports zero.

**Fix.** Check the raw response the engine saved, which is the ground truth for field names:

```bash
python3 -m json.tool runs/<run>/debug_first_enrich_poll.json | head -40
```

The CSV columns are fixed: `owner_name`, `owner_first_name`, `owner_last_name`, `owner_email`,
`owner_phone`, `business_email`, `email_provider`, `owner_role`, `decision_maker_title`, plus an
`enriched` yes/no flag.

---

## Cancelling

### HTTP 500 from `cancel-enrich-job`

**Symptom.** If you cancel by hand with 500 job ids in one call — the documented maximum — you get
an HTTP 500. Through the engine you would see it as a retry storm:

```
  HTTP 500 on cancel-enrich-job — retry 1/8 in 1s
```

**Cause.** A real API bug, found during a 10,027-row bulk enrichment test. The endpoint documents
a 500-id maximum but returns HTTP 500 at that size. With 100 ids it succeeds instantly.

**Fix.** Use the engine, which already batches at 100 and never at 500:

```bash
python3 engine/lp.py cancel runs/<run>
```

Expected output, one line per batch plus a total:

```
CANCEL  enrich batch of 100: {'cancelled': 43, 'already_terminal': 57, 'not_found': 0, 'failed': 0}
CANCEL  totals across 4613 job(s): {'cancelled': 1302, 'already_terminal': 3311, 'not_found': 0, 'failed': 0}
CANCEL  done — partial results are preserved and still retrievable
```

`already_terminal` means the job had already finished — those results are yours and are still
collectable. Cancel also kills the local detached runner and preserves everything on disk, so:

```bash
python3 engine/lp.py csv runs/<run>       # CSV from whatever completed before the cancel
```

This is also the reason rule 2 exists: do not curl these endpoints directly. The engine encodes
the batch sizes, the retries and the pagination that the raw API needs and the docs get wrong.

---

## Diagnosing anything else

Two files in every run directory answer nearly any question you have left.

```
runs/<name>-<stamp>/
  run.log                        human-readable timeline, one line per event
  state.json                     machine state — phase, task ids, counts, error tallies
  job.json                       the exact spec this run executed
  plan.json                      the plan as computed at launch
  leads.jsonl                    every deduped lead from the scrape, raw
  enrich_jobs.jsonl              one {job_id, key, name} per accepted submission
  enriched.jsonl                 one record per completed enrichment
  enrich_failures.jsonl          submissions that never got a job_id, with the reason
  debug_first_scrape_poll.json   first raw scrape response — ground truth for field names
  debug_first_enrich_poll.json   first raw enrich response
  results.csv                    the deliverable
  run.pid                        pid of the detached runner
  DONE | FAILED                  terminal sentinel; FAILED holds the error text
```

### Reading `run.log`

Every line is `[HH:MM:SS] PHASE  message`. The phase prefixes, in the order they appear, are
`START`, `SEARCH`, `POLL`, `INGEST` (CSV mode instead of SEARCH/POLL), `ENRICH`, `OUTPUT`,
`RESULT`, `ERRORS`, `DONE` or `FAILED`. Two prefix conventions matter: a single `!` marks
something you should know about, and `!!` marks something that changed the outcome.

Useful greps:

```bash
grep -E '!!|FAILED' runs/<run>/run.log     # everything that changed the outcome
grep -E '^\[.*\] (RESULT|ERRORS)' runs/<run>/run.log
grep 'post_filter' runs/<run>/run.log      # how many leads each client-side filter removed
tail -f runs/<run>/run.log                 # watch a detached run live
```

### Reading `state.json`

```bash
python3 -m json.tool runs/<run>/state.json | head -60
```

| Key | What it tells you |
|---|---|
| `phase` | `init`, `search`, `scrape_poll`, `ingest`, `enrich_submit`, `enrich_poll`, `output`, `done`, `failed` |
| `scrape_tasks[]` | One entry per batched request: `task_id`, its keywords and locations, `status` (`pending`, `collected`, `failed`), `leads`, `total_results` |
| `leads_total` | Unique leads after dedupe |
| `scrape_reported_total` | What the API said before dedupe — compare the two to see overlap |
| `enrich_target` / `enrich_submitted` / `enrich_completed` | The three numbers behind a count mismatch |
| `api_errors` | Tally of every non-2xx, keyed `endpoint:status` — the run's own error profile |
| `stats` | Final hit counts, the same figures the `RESULT` line prints |
| `error` | Populated only on failure; matches the `FAILED` file |

An empty `api_errors` is the healthy case, and the log says so explicitly:

```
ERRORS  none — no 429s, no 5xx, no rejected submissions
```

### When the field names themselves look wrong

`debug_first_scrape_poll.json` and `debug_first_enrich_poll.json` hold the first raw response of
each phase, written once and never overwritten. If the API changes shape, they are the fastest way
to see it — and the right attachment if you email dylan@localpipe.io.

### Still stuck

Run `doctor`, capture the run's error surface, and send both. Never paste your API key, `.env`, or
anything containing an `lp_` string into an issue or an email.

```bash
python3 engine/lp.py doctor
python3 engine/lp.py status runs/<run>
grep -E '!!|FAILED' runs/<run>/run.log
```

---

**See also:** [../reference/cli.md](../reference/cli.md) ·
[../reference/job-spec.md](../reference/job-spec.md) ·
[../reference/credits.md](../reference/credits.md) ·
[control-costs.md](control-costs.md) ·
[../explanation/architecture.md](../explanation/architecture.md) ·
[../tutorial/first-list.md](../tutorial/first-list.md)
