# Reference: the CLI

Every command in this repo, its arguments, its output and its exit code. This is a lookup
document — if you want to be walked through a first run, read
[../tutorial/first-list.md](../tutorial/first-list.md) instead.

Three executables do all the work:

| Executable | What it owns |
|---|---|
| `engine/lp.py` | The whole pipeline: plan, run, poll, resume, cancel, re-emit CSV, self-check |
| `engine/categories.py` | Plain English to Google's category taxonomy. Offline, no API key |
| `scripts/preview_csv.py` | Reads a finished `results.csv` and reports hit rates and send-readiness |
| `scripts/setup.sh` | One-command onboarding: Python check, `.env`, key, doctor |

## Conventions

Run everything from the repo root. All example paths are relative to it.

The engine is Python 3.8+ standard library only — no `pip install`, no virtualenv. Commands that
touch the network (`run`, `resume`, `cancel`, `doctor`) need an API key; `plan`, `csv`,
`status`, everything in `categories.py`, and `preview_csv.py` do not.

`scripts/preview_csv.py` ships without the executable bit, so invoke it as
`python3 scripts/preview_csv.py ...`. `scripts/setup.sh` is executable and runs as `./scripts/setup.sh`.

---

## Environment variables

| Variable | Default | Effect |
|---|---|---|
| `LOCALPIPE_API_KEY` | none | Your `lp_...` key. Required by every command that hits the API |
| `LOCALPIPE_API_BASE` | `https://uunrlffonnvmbsstkpze.supabase.co/functions/v1` | API host. Change only to point at a staging environment or a proxy |
| `LOCALPIPE_CATEGORIES_CSV` | unset | Absolute path to a category export used instead of `data/categories.csv` |
| `LOCALPIPE_CREDITS_EMAIL` | `2` | Credits per owner email, used by the `plan` ceiling |
| `LOCALPIPE_CREDITS_PHONE` | `10` | Credits per owner phone, used by the `plan` ceiling |
| `LOCALPIPE_CREDITS_GENERAL_EMAIL` | `1` | Credits per business email, used by the `plan` ceiling |

### Key resolution order

`engine/lp.py` looks for the key in three places and takes the first hit:

1. The `LOCALPIPE_API_KEY` environment variable.
2. `./.env` at the repo root — a line starting with `LOCALPIPE_API_KEY`, value optionally quoted.
3. `./engine/.env`, same format.

If none of them has it, the command exits 1 with:

```
No API key. Put LOCALPIPE_API_KEY=... in ./.env or export it in your shell.
```

`doctor` tells you which source it used. Put the key in `.env` and you never need a shell prefix;
`scripts/setup.sh` writes it there for you and `chmod 600`s the file.

### Category taxonomy resolution order

`LOCALPIPE_CATEGORIES_CSV` (only if the path exists) → `data/categories.csv`, which ships with the
repo → the last alphabetical match for `**/*business-categories*.csv` anywhere under the repo. If
all three miss, the command exits 1 and tells you to re-clone.

### The credit overrides only change the estimate

`LOCALPIPE_CREDITS_*` feed the `MAX CREDITS` ceiling that `plan` prints. They have no effect on
what LocalPipe actually bills you. Raise them if you want a more conservative ceiling; the defaults
are the published per-item rates, and the ceiling assumes a 100% hit rate so
the ceiling never understates spend. See [credits.md](credits.md).

All three are parsed with `int()`, so a fractional override such as `0.25` raises a `ValueError`
before the command does anything. Use whole numbers.

---

## `engine/lp.py doctor`

```
python3 engine/lp.py doctor
python3 engine/lp.py check      # identical — 'check' is an alias
```

**Arguments:** none. **Flags:** none.

Six checks, in order: Python version, category taxonomy, API key presence and shape, TLS trust
store, API reachability, and whether the key actually authenticates. The last check cancels a
non-existent job ID, which is free — `doctor` cannot spend a credit.

```console
$ python3 engine/lp.py doctor

LocalPipe GTM Engine — doctor

  OK python       3.13.3
  OK taxonomy     4,285 categories · data/categories.csv
  OK api key      ...a15a (35 chars, from .env) — OK
  OK tls          verified via certifi bundle
  OK api reach    HTTP 404 · https://uunrlffonnvmbsstkpze.supabase.co/functions/v1
  OK key valid    authenticated (zero-cost probe — no credits used)

  All checks passed. Try your first list:

    python3 engine/lp.py plan jobs/examples/01-austin-plumbers.json
```

`HTTP 404` on the reachability line is expected and healthy. That probe requests a task ID that
does not exist purely to prove DNS, TLS and routing work; any HTTP response at all is a pass, and
only a transport error (status `0`) fails it.

The `tls` line reads either `verified via system store` or `verified via certifi bundle`. The
second is what you get on a python.org macOS build whose CA file was never linked. Certificate
verification is never disabled either way.

**Exit codes:** `0` when every check passes. `1` when any check fails, with a numbered fix list
printed under `Fix these before running a job:`.

---

## `engine/lp.py plan`

```
python3 engine/lp.py plan <job.json>
```

| Argument | Required | Meaning |
|---|---|---|
| `<job.json>` | yes | Path to a job spec. See [job-spec.md](job-spec.md) |

Resolves your plain-English queries against the Google category taxonomy, chunks the keyword ×
location grid into the minimum number of `/maps-search` requests, applies the filter validation
rules, and prints a cost ceiling. It sends nothing to the API and needs no key. Run it before
every job — this is the step that catches a mistyped category before it costs you a scrape.

### Example: search mode

```console
$ python3 engine/lp.py plan jobs/examples/01-austin-plumbers.json

  JOB          austin-plumbers
  CATEGORIES   ['plumber']
  LOCATIONS    1 — Austin, TX
  FILTERS      {'has_website': True}
  BATCHING     1 keyword x location pairs -> 1 /maps-search request(s)
  LIMIT        200 per request (shared task cap across its pairs)
  MAX LEADS    200
  ENRICH       email, general_email | target: owner | cap 200 leads
  MAX CREDITS  600
               @ 3 credits/lead — ceiling, not a bill;
               credits are only charged when data is actually found.
```

### Example: Find ALL across a metro

```console
$ python3 engine/lp.py plan jobs/examples/03-metro-sweep-multi-trade.json

  JOB          phoenix-metro-trades
  CATEGORIES   ['plumber', 'hvac contractor', 'electrician', 'roofer', 'landscaper']
  LOCATIONS    9 — Phoenix, AZ, Scottsdale, AZ, Tempe, AZ, Mesa, AZ, Chandler, AZ, Gilbert, AZ, Glendale, AZ, Peoria, AZ (+1 more)
  FILTERS      {'min_rating': 4.0, 'has_website': True}
  BATCHING     45 keyword x location pairs -> 1 /maps-search request(s)
  LIMIT        all  (Find ALL mode — no cap)
  MAX LEADS    unbounded
  ENRICH       email, general_email | target: owner | cap 2500 leads
  MAX CREDITS  7,500
               @ 3 credits/lead — ceiling, not a bill;
               credits are only charged when data is actually found.
```

Forty-five keyword × location pairs collapse into one request, because `query` accepts up to five
values and `location` up to twenty-five. That is the whole point of the engine. `MAX LEADS` is
`unbounded` under Find ALL, but `MAX CREDITS` is still finite here because `enrich.max_leads` caps
the billable side at 2,500. Without that cap the line reads
`MAX CREDITS  unbounded (Find ALL + enrich)`.

### Example: warnings

`plan` never silently discards a field. Bad filters, ambiguous categories and self-defeating
combinations are all surfaced with a `!` marker:

```console
$ python3 engine/lp.py plan jobs/warn-demo.json

  JOB          warn-demo
  CATEGORIES   ['human resource consulting']
    ! low confidence: 'consulting' -> 'human resource consulting' (confidence 0.78); alternatives: ['consultant', 'scouting', 'construction']
  LOCATIONS    1 — 78701
  FILTERS      {'min_rating': 4.0, 'radius_km': 40}
  POST-FILTERS {'is_claimed': False}  (applied before enrichment)
    ! 'is_claimed' is not a server-side filter and was dropped — use post_filters.is_claimed instead
    ! has_phone:false excludes every listing WITH a phone — dropped
  BATCHING     1 keyword x location pairs -> 1 /maps-search request(s)
  LIMIT        100 per request (shared task cap across its pairs)
  MAX LEADS    100
  ENRICH       email, phone, general_email | target: owner
  MAX CREDITS  1,300
               @ 13 credits/lead — ceiling, not a bill;
               credits are only charged when data is actually found.
```

Every warning the planner can emit:

| Warning | Trigger | What the engine does |
|---|---|---|
| `! low confidence: '<term>' -> '<category>' (confidence <n>)` | Best taxonomy match scored below 0.90 | Uses the best match anyway. **Stop and pick one of the alternatives** — the wrong category wastes the whole run |
| `! '<key>' is not a server-side filter and was dropped — use post_filters.<key> instead` | A `post_filters` key was placed in `search.filters` | Drops it. Move it to `post_filters` |
| `! '<key>' is not a server-side filter and was dropped (valid: ...)` | An unrecognized key in `search.filters` | Drops it and lists the valid set |
| `! has_phone:false excludes every listing WITH a phone — dropped` | `filters.has_phone: false` | Drops it. The API reads this the opposite way from how it looks |
| `! has_website:false + enrich.require_website:true would discard EVERY lead — forcing require_website:false` | Contradictory spec | Forces `require_website` off so the run survives |

Valid server-side filter keys are `min_rating`, `max_rating`, `min_reviews`, `max_reviews`,
`has_website`, `has_phone`, `price_level`, `opens_before`, `closes_after` and `radius_km`.
Anything else is dropped with a warning.

### Example: CSV mode

When the spec has a `source.csv` block instead of a `search` block, `plan` reads the file, maps
its headers, dedupes it and reports what it found:

```console
$ python3 engine/lp.py plan jobs/examples/04-enrich-existing-csv.json

  JOB          enrich-sample
  SOURCE       sample.csv
  ROWS         4 in file
               1 skipped (no business name)
  UNIQUE       2 after dedupe  (1 duplicate rows dropped)
  NO WEBSITE   1 (enriched via name + location lookup)
  MAPPED       city, full_address, name, phone, rating, state, website
  THROTTLE     900/min -> ~0 min to submit all 2
  ENRICH       email, general_email | target: owner
  MAX CREDITS  6
               @ 3 credits/lead — ceiling, not a bill;
               credits are only charged when data is actually found.
```

`MAPPED` lists the internal field names your headers resolved to, so you can confirm the columns
you care about were actually recognized. `THROTTLE` estimates submission time at the engine's
900 requests/minute throttle — a 10,000-row file takes roughly 11 minutes just to submit.

**Exit codes:** `0` on success. `1` if the file is missing, is not valid JSON, has neither
`search.queries`/`search.locations` nor `source.csv`, or names a `source.csv` that does not exist.

---

## `engine/lp.py run`

```
python3 engine/lp.py run <job.json> [--detach]
```

| Argument / flag | Required | Meaning |
|---|---|---|
| `<job.json>` | yes | Path to a job spec |
| `--detach` | no | Fork the pipeline into a background process and return immediately |

Creates `runs/<slug>-<YYYYmmdd-HHMMSS>/`, writes `job.json` and `plan.json` into it, then executes
the full chain: submit batched `/maps-search` → poll every task to terminal → paginate every
offset → dedupe → apply post-filters → one `/enrich` per surviving lead → poll every enrichment job
to terminal → write `results.csv`.

There are no timeouts anywhere in that chain, by design. Jobs never expire server-side, so exiting
early on a timer would abandon work you have already paid for.

**Always use `--detach` from an agent.** Without it the process holds your terminal for the full
run, which is legitimately 5 to 30+ minutes; the verified 200-lead Austin plumbers run took about
27 minutes, of which roughly 14 was the Maps scrape alone. `--detach` starts a new session group,
so the run survives your shell closing.

```console
$ python3 engine/lp.py run jobs/examples/01-austin-plumbers.json --detach
[10:15:00] START   austin-plumbers  (1 search request(s), 1 pairs, limit=200/pair)
detached pid=41207
run_dir=/Users/you/localpipe-gtm/runs/austin-plumbers-20260819-101500
watch: python3 engine/lp.py status runs/austin-plumbers-20260819-101500
```

The detached child is literally `lp.py resume <run_dir>`, with its stdout and stderr appended to
`run.log`. Its PID lands in `run.pid`.

Two details that surprise people:

- `--detach` is detected anywhere in the argument list, but the job path must be the first
  argument. `run --detach jobs/x.json` will try to open `--detach` as a job file.
- The run directory name comes from `job.name` slugified, plus a timestamp. Two runs of the same
  spec in the same second would collide; in practice the second-resolution stamp prevents it.

**Exit codes:** `0` when the run completes and `results.csv` is written. `1` on a fatal error —
bad key, no credits, a systemic submission failure, or an unhandled exception. The failure text is
written to both `run.log` and a `FAILED` sentinel file. When detached, the parent always exits `0`
after forking; the child's outcome is only visible through `status`.

---

## `engine/lp.py status`

```
python3 engine/lp.py status [run_dir]
```

| Argument | Required | Meaning |
|---|---|---|
| `run_dir` | no | Path to a run directory. Defaults to the most recently modified directory under `runs/` |

Reads `state.json` and the `DONE`/`FAILED` sentinels off disk and prints a summary plus the last
twelve lines of `run.log`. It makes no network calls, costs nothing, and returns instantly, so it
is safe to call every 30 to 60 seconds while a job runs.

```console
$ python3 engine/lp.py status
run      runs/austin-plumbers-20260819-101500
phase    enrich_poll  [running]
scrape   1/1 task(s) collected
leads    200
enrich   137/200 complete (target 200)
api errs {"enrich:429": 3, "enrich:recovered_after_retry": 3}

--- last 12 log lines ---
[10:15:00] START   austin-plumbers  (1 search request(s), 1 pairs, limit=200/pair)
[10:15:01] SEARCH  submitting 1 batched /maps-search request(s) (1 keyword x location pairs)
[10:15:02]   task 7f21c0d4-6b1e-4a02-9c33-2b8e5f0a1d77  <- 1 kw x 1 loc
[10:15:02] POLL    1 scrape task(s); 0 lead(s) already on disk
[10:15:03]   task 7f21c0d4-6b1e-4a02-9c33-2b8e5f0a1d77: processing 3/12 units, 41 leads
[10:29:18]   task 7f21c0d4-6b1e-4a02-9c33-2b8e5f0a1d77: DONE  total_results=200 new_after_dedupe=200
[10:29:18] POLL    complete — 200 unique lead(s) collected (API reported 200 across tasks, pre-dedupe)
[10:29:19] ENRICH  target 200 lead(s); 0 already submitted; 200 to submit
[10:29:41]   attempted 100/200  accepted 100
[10:30:04] ENRICH  count assertion OK — 200 submissions == 200 leads
[10:30:04] POLL    200 enrichment job(s) outstanding (0 already collected)
[10:39:12]   enriched 137/200  (63 pending)  [api errors: {'enrich:429': 3, 'enrich:recovered_after_retry': 3}]
```

Fields, all optional except the first two:

| Line | Meaning |
|---|---|
| `run` | Run directory, relative to the repo root |
| `phase` | Current phase, suffixed `[running]`, `[DONE]` or `[FAILED]` |
| `scrape` | Scrape tasks collected out of tasks submitted |
| `leads` | Unique leads on disk after dedupe |
| `enrich` | Enrichment jobs completed / submitted, and the target lead count. Submitted below target means the count assertion tripped |
| `stats` | Final tallies, only present once the run reaches `output` |
| `api errs` | Every non-2xx the API returned, keyed by endpoint and status |
| `error` | The failure message, only present on a failed run |

Phase values, in order:

| Phase | What is happening |
|---|---|
| `init` | Run directory created, nothing submitted |
| `search` | Submitting batched `/maps-search` requests (search mode) |
| `ingest` | Reading and deduping the source CSV (CSV mode) |
| `scrape_poll` | Waiting on scrape tasks and paginating results |
| `enrich_submit` | Fanning out one `/enrich` per lead |
| `enrich_poll` | Waiting on enrichment jobs |
| `output` | Merging and writing `results.csv` |
| `done` | Finished. A `DONE` file exists |
| `failed` | Aborted. A `FAILED` file exists containing the reason |

An `[api errors: {'enrich:429': 3}]` suffix on a log line is not a problem in itself — a 429 that
is followed by `recovered_after_retry` was retried and accepted. A 429 with no matching recovery
is a record that never reached the queue.

**Exit codes:** `0` normally. `1` with `No runs yet.` when `runs/` is absent or empty and no
directory was given.

---

## `engine/lp.py resume`

```
python3 engine/lp.py resume <run_dir> [--detach]
```

| Argument / flag | Required | Meaning |
|---|---|---|
| `<run_dir>` | yes | An existing run directory containing `job.json` |
| `--detach` | no | Continue in a background process |

Picks a run back up from whatever phase `state.json` records and carries it to completion. Every
phase writes to disk before advancing, so `resume` re-submits nothing:

- Already-submitted `/maps-search` tasks are skipped by index.
- Leads already in `leads.jsonl` are skipped by dedupe key.
- Leads already in `enrich_jobs.jsonl` are not re-submitted, so **resume cannot double-bill you**.
- Enrichment jobs already in `enriched.jsonl` are not re-polled.

`resume` deletes any `DONE` or `FAILED` sentinel before starting, so a previously failed run is
not reported as failed while it is being retried.

Reach for it when you see `!! COUNT MISMATCH`, after a `!! FATAL` abort whose cause you have
fixed, or after the machine went to sleep mid-run.

```console
$ python3 engine/lp.py resume runs/austin-plumbers-20260819-101500 --detach
detached pid=41988
run_dir=/Users/you/localpipe-gtm/runs/austin-plumbers-20260819-101500
watch: python3 engine/lp.py status runs/austin-plumbers-20260819-101500
```

**Exit codes:** `0` on completion. `1` if the directory has no `job.json` (`No job.json in ...`),
or on the same fatal conditions as `run`.

---

## `engine/lp.py cancel`

```
python3 engine/lp.py cancel [run_dir]
```

| Argument | Required | Meaning |
|---|---|---|
| `run_dir` | no | Defaults to the most recently modified directory under `runs/` |

Stops an in-flight run. Three things happen, in order:

1. Every scrape task not yet `collected` or `failed` is sent to `/cancel-scrape-job`.
2. Every enrichment job with no result in `enriched.jsonl` is sent to `/cancel-enrich-job`, in
   batches of 100.
3. The local runner named in `run.pid` gets a `SIGTERM`.

Partial results are preserved. Everything already in `leads.jsonl` and `enriched.jsonl` stays on
disk, and `lp.py csv` will turn it into a CSV.

```console
$ python3 engine/lp.py cancel runs/bulk-enrich-20260819-093000
[11:04:22] CANCEL  enrich batch of 100: {'cancelled': 100, 'already_terminal': 0, 'not_found': 0, 'failed': 0}
[11:04:23] CANCEL  enrich batch of 100: {'cancelled': 61, 'already_terminal': 39, 'not_found': 0, 'failed': 0}
[11:04:24] CANCEL  totals across 200 job(s): {'cancelled': 161, 'already_terminal': 39, 'not_found': 0, 'failed': 0}
[11:04:24] CANCEL  stopped local runner
[11:04:24] CANCEL  done — partial results are preserved and still retrievable
```

`already_terminal` means the job finished before the cancel landed — you were billed for it, and
its data is yours. In a bulk enrichment we cancelled deliberately, 4,613 submitted jobs came back
as 1,302 cancelled and 3,311 already completed, which is the normal shape at that scale: the queue
drains faster than you can call it off.

The 100-per-batch size is not cosmetic. `POST /cancel-enrich-job` returns HTTP 500 when given 500
job IDs — the documented maximum — but succeeds instantly with 100. That is a real API bug this
engine works around.

**Exit codes:** `0`. Note that `cancel` with no argument and no `runs/` directory raises a
`TypeError` rather than a clean message; pass the directory explicitly if you are scripting it.

---

## `engine/lp.py csv`

```
python3 engine/lp.py csv [run_dir]
```

| Argument | Required | Meaning |
|---|---|---|
| `run_dir` | no | Defaults to the most recently modified directory under `runs/` |

Re-runs the output phase against whatever is on disk: joins `leads.jsonl` to `enriched.jsonl`,
rewrites `results.csv`, recomputes the stats block in `state.json`, and writes a `DONE` sentinel.
Makes no network calls and costs nothing.

Use it to get a usable file out of a cancelled or still-running job, or after hand-editing
`leads.jsonl`.

```console
$ python3 engine/lp.py csv runs/austin-plumbers-20260819-101500
[11:12:40] OUTPUT  /Users/you/localpipe-gtm/runs/austin-plumbers-20260819-101500/results.csv
[11:12:40] RESULT  200 leads | 148 owner names | 48 owner emails | 0 phones | 54 business emails
[11:12:40] ERRORS  none — no 429s, no 5xx, no rejected submissions
[11:12:40] DONE
```

That `RESULT` line is the real one from the verified Austin plumbers run: 200 leads, 74% owner
names, 24% verified owner emails, 27% business emails, 51% with an email of some kind.

One caveat worth knowing: `csv` writes a `DONE` sentinel even if enrichment jobs are still
outstanding. Check `status` before you treat the file as final.

**Exit codes:** `0`. `1` if the run directory has no `job.json`.

---

## `engine/categories.py`

`/maps-search` matches your `query` against Google's official category list. An exact match filters
results to that category only, which is the difference between `plumber` (clean) and `plumbing`
(hardware stores, supply houses, handymen). This tool shows you what your words will become before
you spend anything. It reads only the local CSV — no key, no network.

Running it with no arguments, or with an unknown subcommand, prints usage and exits `1`.

### `resolve`

```
python3 engine/categories.py resolve <term> [<term> ...]
```

Scores every term against all 4,285 categories and prints the best match, then a JSON block with
the top five for each. A leading `OK ` means the score was 0.90 or above; `?? ` means it was not,
and the alternatives are printed underneath.

```console
$ python3 engine/categories.py resolve "med spas" "roofers"
OK 'med spas'                   -> 'medical spa' (1.0)
OK 'roofers'                    -> 'roofer' (0.97)

{
  "med spas": [
    {
      "category": "medical spa",
      "score": 1.0
    },
    {
      "category": "spa",
      "score": 0.81
    },
    ...
  ]
}
```

A score of `1.0` means either an exact string match or a hit in the built-in alias table, which
maps business-speak that is not in Google's taxonomy onto what is — `hvac` to `hvac contractor`,
`med spa` to `medical spa`, `realtor` to `real estate agency`, `mechanic` to `auto repair shop`.
`0.97` means the terms stem to the same set (`roofers` and `roofer`).

This is the same resolver `plan` uses, so anything below 0.90 here is exactly what will show up as
`! low confidence` there.

### `expand`

```
python3 engine/categories.py expand <term>
```

Every category whose stems contain the term. Use it when one word covers a family and you want to
see the family before choosing.

```console
$ python3 engine/categories.py expand "restaurant"
263 categories
restaurant
afghan restaurant
afghani restaurant
african restaurant
alsace restaurant
american restaurant
...
```

Results are sorted by word count then alphabetically, so the broadest term is always first. Note
that you cannot put all 263 into one job — `query` accepts at most five values per request, and the
engine chunks accordingly.

### `grep`

```
python3 engine/categories.py grep <substring>
```

Raw substring search, no stemming, no scoring. The escape hatch for when `resolve` picked something
you did not expect and you want to see the neighbourhood.

```console
$ python3 engine/categories.py grep "roof"
6 categories
auto sunroof shop
damp proofing service
roofer
roofing contractor
roofing supply store
waterproofing company
```

### `count`

```
python3 engine/categories.py count
```

Taxonomy size and the file it came from. Useful for confirming a `LOCALPIPE_CATEGORIES_CSV`
override actually took effect.

```console
$ python3 engine/categories.py count
4285 categories from /Users/you/localpipe-gtm/data/categories.csv
```

---

## `scripts/preview_csv.py`

```
python3 scripts/preview_csv.py <results.csv> [--sample N]
```

| Argument / flag | Default | Meaning |
|---|---|---|
| `<results.csv>` | required | Path to a finished results file |
| `--sample N` | `8` | How many example rows to print |

Summarizes a results file without opening it in a spreadsheet: column coverage, the send-readiness
split, email provider mix, a `not found` tripwire, and a sample of rows that have both an owner
name and a verified email. This is what you run before handing a list to anyone.

**The file path must come before `--sample`.** The argument parser takes the first non-`--`
argument as the path, so `preview_csv.py --sample 20 results.csv` treats `20` as the filename and
fails.

```console
$ python3 scripts/preview_csv.py runs/austin-plumbers-20260819-101500/results.csv --sample 3

  results.csv  —  200 rows

  COVERAGE
    owner_name       █████████████████████·······    148  74.0%
    owner_email      ███████·····················     48  24.0%
    owner_phone      ····························      0   0.0%
    business_email   ████████····················     54  27.0%
    website          ████████████████████████████    200 100.0%
    phone            ████████████████████████████    200 100.0%
    rating           ████████████████████████████    200 100.0%

  SEND-READINESS
    verified owner email       48  24.0%   send now
    business email only        54  27.0%   VERIFY FIRST — unverified on credit plans
    no email                   98  49.0%   phone or skip

  EMAIL PROVIDERS   google 48

  OK  no 'not found' strings — safe to import

  SAMPLE (owner name + verified email)

    Example Plumbing Co 1  Jordan Vega           jordan@example1.com
    Example Plumbing Co 2  Jordan Vega           jordan@example2.com
    Example Plumbing Co 3  Jordan Vega           jordan@example3.com
```

The four enrichment rates above are the measured Austin plumbers run. The scrape-column coverage
and the sample rows are illustrative — `website` reads 100% here only because that job set
`has_website: true`.

Three sections deserve attention:

- **SEND-READINESS** is the only number that matters operationally. `owner_email` results are
  verified and safe to send to. `business email only` rows are **unverified** on credit-based
  plans; run them through a verifier or you will burn your sending domain. Read
  [../explanation/compliance.md](../explanation/compliance.md) before your first send.
- **`not found` tripwire.** The engine converts the API's literal `"not found"` string to a blank
  cell, so this should always report `OK`. If it ever flags cells, something bypassed
  `phase_output` — do not import the file.
- **COVERAGE** only lists columns that exist in the file, so a scrape-only run shows a shorter
  block.

**Exit codes:** `0` normally. `1` with usage text if no path was given, or with
`<path> has no data rows.` if the file has a header and nothing else. A missing file raises
`FileNotFoundError`.

---

## `scripts/setup.sh`

```
./scripts/setup.sh                              # interactive: prompts for your key
LOCALPIPE_API_KEY=lp_... ./scripts/setup.sh     # non-interactive
```

One-command onboarding. It finds a Python 3.8+ interpreter (trying `python3` then `python`),
confirms there are no dependencies to install, copies `.env.example` to `.env` if needed, writes
your key into it while preserving the rest of the file, `chmod 600`s it, and then runs `doctor`.

Key precedence inside the script: the `LOCALPIPE_API_KEY` environment variable wins; otherwise an
existing non-placeholder key already in `.env` is kept; otherwise you are prompted. In a
non-interactive shell with no key available it warns and continues, so `doctor` still reports what
is missing.

A key that does not start with `lp_` produces a warning but is still saved — the shape check is
advice, not a gate.

**Exit codes:** it exits with `doctor`'s exit code — `0` if every check passed, `1` otherwise. It
exits `1` early and prints per-platform install instructions if no suitable Python is found.

---

## The run directory

Every run gets `runs/<job-name-slug>-<YYYYmmdd-HHMMSS>/`. Nothing is ever written outside it, and
every phase writes to disk before advancing, which is what makes `resume` exact.

| File | Written by | What it is | When you need it |
|---|---|---|---|
| `job.json` | `run` | The fully normalized job spec — defaults filled in, invalid filters already stripped | Confirming what actually ran, as opposed to what you wrote. `resume` reads this |
| `plan.json` | `run` | The plan block as data, minus the request array | Checking the cost ceiling and resolved categories after the fact |
| `run.log` | every phase | Timestamped narrative of the whole run. A detached run's stdout and stderr also land here | First place to look for anything. `status` tails the last 12 lines |
| `state.json` | every phase | Machine-readable progress: phase, task list, counters, stats, error tallies | What `resume` and `status` read. Written atomically via a `.tmp` rename, so it is never half-written |
| `run.pid` | `run --detach`, `resume --detach` | PID of the detached runner | `cancel` uses it to send `SIGTERM`. Check it with `ps` if you suspect the run died silently |
| `leads.jsonl` | `scrape_poll`, `ingest` | One raw lead object per line, post-dedupe, exactly as the API returned it | The source of truth for the scrape. Inspect it when a CSV column looks wrong — the field is either here or it was never returned |
| `enrich_jobs.jsonl` | `enrich_submit` | One line per accepted submission: `job_id`, dedupe `key`, business `name` | The submission ledger. Its line count is what the count assertion compares against the lead count. `resume` reads it to skip work already paid for |
| `enriched.jsonl` | `enrich_poll` | One line per terminal enrichment job: `job_id`, `key`, `clay_row_id`, `records` array, plus `error` on failures | Where the owner data lives before it becomes a CSV. Check `records[0]` here when a field is blank in the CSV |
| `enrich_failures.jsonl` | `enrich_submit` | Submissions the API rejected, with the error text | Only exists if something failed. Read it before you `resume` |
| `results.csv` | `output`, `csv` | The deliverable | The thing you actually use |
| `debug_first_scrape_poll.json` | `scrape_poll` | The first raw `/get-scrape-results` response of the run, pretty-printed | Field-name surprises. Written once and never overwritten, so it always shows the original shape |
| `debug_first_enrich_poll.json` | `enrich_poll` | The first raw `/get-job-results` response of the run | Same purpose, for the enrichment side. This is where you confirm `business_email` vs `general_email` |
| `DONE` | `output`, `csv` | Empty-ish sentinel containing the completion timestamp | Presence means the run finished. `status` reports `[DONE]` |
| `FAILED` | failure handler | Sentinel containing the error message | Presence means the run aborted. `resume` deletes it before retrying |

### Reading `state.json`

The keys you will actually look at:

| Key | Meaning |
|---|---|
| `phase` | See the phase table under `status` |
| `started_at`, `updated_at` | UTC ISO-8601 timestamps |
| `scrape_tasks[]` | One entry per submitted `/maps-search` request: `index`, `task_id`, the `query` and `location` arrays it carried, `status` (`pending`/`collected`/`failed`), `leads` collected after dedupe, `total_results` the API reported, `enrichment_contract` |
| `leads_total` | Unique leads on disk |
| `scrape_reported_total` | Sum of `total_results` across collected tasks, pre-dedupe. Compare with `leads_total` to see how much overlap the metro had |
| `enrich_target` | Leads that survived post-filters and caps |
| `enrich_submitted` | Lines in `enrich_jobs.jsonl`. Below `enrich_target` means the count assertion tripped |
| `enrich_completed` | Terminal enrichment jobs collected |
| `stats` | Final tallies: `leads`, `enriched`, `owner_name_found`, `owner_email_found`, `owner_phone_found`, `business_email_found` |
| `api_errors` | Counter keyed `endpoint:status` — for example `enrich:429`, `maps-search:recovered_after_retry`, `poll get-job-results:503` |
| `error` | Failure message, only on a failed run |
| `csv_rows`, `csv_dupes_dropped` | CSV-mode ingest counters |
| `cancel_totals` | Written by `cancel`: `cancelled`, `already_terminal`, `not_found`, `failed` |

### Debugging order

Start at `status`, which tells you the phase. Then:

- Stuck in `scrape_poll` — normal for up to 20+ minutes on a fair-share queue, and the log says so.
  Check `scrape_tasks[].status` in `state.json` for a task marked `failed`.
- Blank enrichment columns — open `debug_first_enrich_poll.json` and confirm the API is returning
  what you expect, then grep `enriched.jsonl` for the lead's dedupe key.
- Fewer rows than you expected — the post-filter log lines in `run.log` say exactly how many leads
  each filter removed, and they run before enrichment so nothing was billed for them.
- `!! COUNT MISMATCH` — compare `wc -l enrich_jobs.jsonl` against `leads_total`, read
  `enrich_failures.jsonl`, then `resume`.

---

## `results.csv` columns

Twenty-four columns, always in this order, always present even when a run enriched nothing. The
first fourteen come from the Maps scrape or your source CSV; the next nine come from enrichment;
the last is a join marker.

| # | Column | Source | Notes |
|---|---|---|---|
| 1 | `business_name` | scrape | The lead's `name` field, renamed on the way out |
| 2 | `website` | scrape | Blank for unclaimed or website-less listings |
| 3 | `phone` | scrape | The **business** switchboard from Google Maps. Not the owner's line |
| 4 | `full_address` | scrape | In CSV mode, synthesized from `city` + `state` if the file had no address column |
| 5 | `city` | scrape | |
| 6 | `rating` | scrape | Google star rating |
| 7 | `review_count` | scrape | |
| 8 | `matched_category` | scrape | The Google category the listing matched. What `post_filters.exclude_categories` tests against |
| 9 | `types` | scrape | List field, joined with `, ` |
| 10 | `price_level` | scrape | Often blank outside retail and hospitality |
| 11 | `is_claimed` | scrape | Whether the Google Business Profile is claimed. Filterable only via `post_filters` |
| 12 | `place_id` | scrape | Google Place ID. The primary dedupe key |
| 13 | `latitude` | scrape | |
| 14 | `longitude` | scrape | |
| 15 | `owner_name` | enrich | Full name |
| 16 | `owner_first_name` | enrich | For mail-merge tokens |
| 17 | `owner_last_name` | enrich | |
| 18 | `owner_email` | enrich | **Verified.** This is the column you send to |
| 19 | `owner_phone` | enrich | Direct line. Only populated when `want_phone` was on |
| 20 | `business_email` | enrich | **Unverified** on credit-based plans. Verify before sending. The field is `business_email`, never `general_email` |
| 21 | `email_provider` | enrich | Mailbox host behind the address — `google`, `microsoft`, and so on |
| 22 | `owner_role` | enrich | Title as found, e.g. `Owner`, `Founder` |
| 23 | `decision_maker_title` | enrich | Populated when you targeted a role rather than the owner |
| 24 | `enriched` | join | `yes` if an enrichment record was joined to this lead, `no` if not. `no` on every row means the enrichment phase never ran |

Every cell is blanked when the API returns its literal `"not found"` sentinel, so that string never
reaches your CRM. An empty cell means "not found or not requested" — the two are distinguishable
only from the job spec.

A note if you plan to re-enrich a `results.csv`: the header auto-mapper reads `state`, `zip` and
`google_business_id` on the way in, but `results.csv` does not emit them. Round-tripping a results
file drops those fields. If you need them, keep the original export.

---

## Engine constants

These are compiled into `engine/lp.py` rather than exposed as environment variables. Change them
only if you know why.

| Constant | Value | What it governs |
|---|---|---|
| `MAX_QUERIES_PER_REQUEST` | 5 | API ceiling on `query` array length |
| `MAX_LOCATIONS_PER_REQUEST` | 25 | API ceiling on `location` array length |
| `LOCALPIPE_RATE_LIMIT` | 900 | Global submission throttle, held under the 1000/min hard cap |
| `SUBMIT_CONCURRENCY` | 8 | Worker threads submitting requests |
| `POLL_CONCURRENCY` | 24 | Worker threads polling. Doubled above 2,000 submissions. Polling is exempt from rate limits |
| `SCRAPE_PAGE_SIZE` | 5000 | `/get-scrape-results` page size, the documented maximum |
| `SCRAPE_POLL_INTERVAL` | 15s | Gap between scrape status polls |
| `STALL_WARN_SECONDS` | 1200 | When to log "still holding". Never an exit condition |
| `MAX_RETRIES` | 8 | Retry budget per request for 429 and 5xx |
| `MAX_UNRECOGNIZED_POLLS` | 20 | Consecutive unrecognized statuses before abandoning one record. Other records continue |

Note the asymmetry in the last row. A single unresolvable job is abandoned; the run is not. The
only conditions that kill a whole run are a 401, a 402, and 25 consecutive submission failures with
zero acceptances — all cases where continuing would waste time or money without producing data.

---

## Exit codes at a glance

| Command | `0` | `1` |
|---|---|---|
| `doctor` / `check` | All checks passed | Any check failed |
| `plan` | Plan printed | Missing/invalid job file, or a job with neither a search nor a source |
| `run` | Run completed, or detached successfully | Fatal error during a foreground run |
| `resume` | Run completed, or detached successfully | No `job.json` in the directory, or a fatal error |
| `status` | Status printed | `No runs yet.` |
| `cancel` | Cancellation issued | — |
| `csv` | CSV re-emitted | No `job.json` in the directory |
| `categories.py` (any subcommand) | Output printed | No arguments, or an unknown subcommand |
| `preview_csv.py` | Summary printed | No path given, or the file has no data rows |
| `setup.sh` | `doctor` passed | No suitable Python, or `doctor` failed |

Any `lp.py` invocation with no arguments or an unrecognized command prints the module usage block
and exits `1`.

---

## See also

- [job-spec.md](job-spec.md) — every field in a job spec
- [credits.md](credits.md) — what each enrichment field costs and why the ceiling is conservative
- [../how-to/troubleshooting.md](../how-to/troubleshooting.md) — every error and its fix
- [../how-to/control-costs.md](../how-to/control-costs.md) — caps, pilots and the credit gate
- [../explanation/architecture.md](../explanation/architecture.md) — why the engine is built this way
- [../explanation/compliance.md](../explanation/compliance.md) — read before you send anything
- [../../CLAUDE.md](../../CLAUDE.md) — the operating protocol Claude Code follows
