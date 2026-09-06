# Reference: credits and cost

What each field costs, where those numbers came from, and how the engine turns them into the
`MAX CREDITS` line you see before a run.

Read this page for the arithmetic and the caveats. For the techniques that reduce spend — caps,
pilots, post-filters, the two-phase census pattern — see
[how to control costs](../how-to/control-costs.md).

**The engine estimates. It does not bill.** Every number on this page is a client-side calculation
performed by `build_plan` in `engine/lp.py`. Your invoice is produced by LocalPipe, from LocalPipe's
own metering. Confirm current rates at [localpipe.io](https://www.localpipe.io) and reconcile
against your dashboard usage log.

Related: [job spec reference](job-spec.md) · [CLI reference](cli.md) ·
[controlling costs](../how-to/control-costs.md) · [compliance](../explanation/compliance.md)

---

## The rates

These are the per-item credit costs published in the pricing section at
[localpipe.io](https://www.localpipe.io), and they are what the engine estimates with:

| Field | Returns | Credits |
|---|---|---:|
| `want_email` | `owner_email` — the decision maker's verified personal address | **2** |
| `want_general_email` | `business_email` — the generic `info@` / `contact@` mailbox | **1** |
| `want_phone` | `owner_phone` — the owner's direct number | **10** |
| Google Maps search | the scrape itself | **free** |

Two things follow from this table, and both matter more than the numbers themselves.

**Phones dominate any job they are switched on for.** At 10 credits, a phone costs five times an
owner email. A 1,000-lead job with email and a business-email fallback has a 3,000-credit ceiling;
switch phones on and it becomes 13,000. That is the single biggest cost decision in a job spec,
which is why `want_phone` defaults to `false` and why the agent is instructed to call the cost out
explicitly whenever someone asks for phone numbers.

**Scraping is free, so exploring a market costs nothing.** You can run a Find-ALL sweep across an
entire metro with `"enrich": { "enabled": false }` and pay zero credits for a complete census of
every business, their ratings, review counts, websites and coordinates. Enrichment is the only
paid step. The [two-phase pattern](../../playbooks/territory-mapping.md) builds on exactly this.

## Ceilings, not bills

Credits are spent **only when contact data is successfully found**. A lead whose owner email
cannot be discovered does not cost you the 2 credits.

`MAX CREDITS` in the plan block is therefore a worst-case ceiling that assumes a 100% hit rate on
every field you asked for — which never happens. Real spend lands below it, often well below.

The ceiling is also pessimistic in a second way: `general_email_fallback_only` means the business
email is only sought when the owner email misses, so most runs pay it on a minority of leads. The
plan block still counts it for every lead, because a ceiling that understates is worse than no
ceiling at all.

Measured against the verified Austin run — 200 leads, owner email plus business-email fallback,
600-credit ceiling — 48 owner emails and 54 business emails were actually found, so real
consumption was roughly 150 credits against a 600 ceiling.

## Overriding the rates

If your plan bills at different rates, point the estimator at the real numbers:

```bash
LOCALPIPE_CREDITS_EMAIL=2 LOCALPIPE_CREDITS_PHONE=10 \
  python3 engine/lp.py plan jobs/my-job.json
```

The engine estimates; it does not bill. Confirm current rates on
[localpipe.io](https://www.localpipe.io) and against your usage log in the app before relying on
these figures for budgeting.

The constants live at the top of `engine/lp.py` with the same table in a comment:

```python
CREDITS_PER_EMAIL         = int(os.environ.get("LOCALPIPE_CREDITS_EMAIL", 2))
CREDITS_PER_PHONE         = int(os.environ.get("LOCALPIPE_CREDITS_PHONE", 10))
CREDITS_PER_GENERAL_EMAIL = int(os.environ.get("LOCALPIPE_CREDITS_GENERAL_EMAIL", 1))
```

---

## What is free

Only enrichment is metered. Everything else in this repo costs nothing.

| Operation | Cost |
|---|---|
| Google Maps scraping (`/maps-search`) | Free on all plans |
| Polling scrape results, including every pagination offset | Free |
| Polling enrichment jobs (`get-job-results`) | Free — polling endpoints are also exempt from rate limits |
| `python3 engine/lp.py plan` | Free, and does not touch the network at all |
| `python3 engine/lp.py doctor` | Free — the authentication probe is a cancel call against a fake job ID, chosen precisely because it cannot spend anything |
| `python3 engine/lp.py status` | Free — reads local files only |
| `python3 engine/lp.py csv` | Free — re-emits `results.csv` from work already on disk |
| `python3 engine/lp.py cancel` | Free |
| `python3 engine/lp.py resume` | Free for work already done; it re-submits nothing already in `enrich_jobs.jsonl` |
| A run with `"enrich": { "enabled": false }` | Free end to end — no credit line is printed at all |

That last row is the basis of the two-phase pattern: take the whole market census for nothing, then
pay to enrich only the slice worth contacting. See
[territory mapping](../../playbooks/territory-mapping.md).

---

## Credits are charged only when data is found

A `/enrich` call that comes back without an owner email does not cost an owner-email credit. The API
returns the literal string `not found` for a miss — the engine blanks it in the CSV so the string
never reaches your CRM — and a miss is not a billable find.

This is why the ceiling and the bill diverge so widely. Our production Austin run is the clearest
illustration. 200 leads with `want_email` and `want_general_email` gives a ceiling of 600 credits.
It returned 48 verified owner emails and 54 business emails. Priced at the engine's rates, that is
`48 × 2 + 54 × 1 = 150` credits — about a quarter of the ceiling.

Treat that 150 as arithmetic, not as a billed figure: it is the measured hit counts multiplied by
the engine's assumed rates. The point is the shape of the gap, not the exact number.

---

## Owner names may not come out of the credit pool

`owner_name`, `owner_first_name`, `owner_last_name` and `owner_role` appear in `results.csv` and are
not priced anywhere in the engine — `credits_per_lead` has no owner-name term. On LocalPipe's
subscription plans, owner-name lookups are generally drawn from a separate plan allotment (a monthly
quota of records) rather than from the credit balance that emails and phones consume, which is why
they do not appear in the ceiling.

**The engine does not model that allotment and cannot warn you when you approach it.** A job that
fits comfortably inside your credit balance can still exhaust a monthly record quota. If you are on
a subscription plan, the quota is visible in your dashboard and nowhere in this repo. Check it
before a large sweep.

If your plan bills owner names out of the credit pool, the ceilings on this page understate that
component, and there is no environment variable for it — you would need to add the term to
`build_plan` yourself.

---

## The arithmetic

`build_plan` computes one per-lead figure and multiplies it by the number of leads that could be
billed:

```
credits_per_lead = (2 if want_email      else 0)
                 + (10 if want_phone     else 0)
                 + (1 if want_general_email else 0)

max_credits      = billable_leads × credits_per_lead
```

`billable_leads` resolves in this order:

| Situation | `billable_leads` |
|---|---|
| Search mode, integer `limit` | `requests × limit` (the API's `expected_max`), where `requests` = one per keyword after the split |
| Search mode, integer `limit`, plus `enrich.max_leads` | the smaller of the two |
| Search mode, `"limit": "all"`, no cap | `None` — genuinely unbounded, the plan prints `unbounded (Find ALL + enrich)` |
| Search mode, `"limit": "all"`, plus `enrich.max_leads` | `enrich.max_leads` |
| CSV mode | unique rows after dedupe, capped by `enrich.max_leads` if set |

Note that `pairs` counts **resolved** categories: duplicate resolutions collapse first, so
`["plumber", "plumbers"]` is one keyword, not two.

### Per-lead cost by configuration

| `want_email` | `want_phone` | `want_general_email` | Credits/lead |
|:---:|:---:|:---:|---:|
| — | — | yes | 1 |
| yes | — | — | 2 |
| yes | — | yes | 3 |
| — | yes | — | 10 |
| — | yes | yes | 11 |
| yes | yes | — | 12 |
| yes | yes | yes | 13 |

Enrichment disabled: 0, and no credit line is printed.

### Two deliberate conservatisms

**`general_email_fallback_only` is ignored by the estimate.** With it set to `true` — the default —
a business-email lookup only fires when the owner email misses, so on a job with a 24% owner-email
rate roughly three quarters of leads reach the fallback rather than all of them. The ceiling assumes
all of them do. A worst case that assumes the best case is not a worst case.

**Per-pair limits are ceilings, not quotas.** `"limit": 300` in a city with 90 plumbers returns 90.
The plan counts 300.

### What the estimate cannot see

Three things reduce real spend and are invisible to `plan`, because none of them is knowable until
the scrape has run:

- **`post_filters`** — `is_claimed`, `require_phone`, name and category exclusions. Applied after the
  scrape and before enrichment, so they save the expensive part, but the plan block has no idea how
  many leads they will remove.
- **`enrich.require_website`** — same timing, same invisibility.
- **Dedupe.** Neighbouring suburbs return many of the same businesses. The ceiling counts every pair
  at full value.

The run log accounts for all of it after the fact:

```
  post_filters: 1204 -> 298 leads (906 excluded before spending any credits)
ENRICH  require_website=true dropped 214 lead(s) without a site
```

---

## Worked examples

All figures are ceilings at the engine's rates. Actual spend depends on hit rate.

### 1. Bounded pilot — 200 leads, email with business-email fallback

```jsonc
"search": { "queries": ["plumbers"], "locations": ["Austin, TX"], "limit": 200 },
"enrich": { "want_email": true, "want_general_email": true, "max_leads": 200 }
```

1 pair × 200 = 200 leads, at 2 + 1 = 3 credits/lead.

```
  MAX LEADS    200
  ENRICH       email, general_email | target: owner | cap 200 leads
  MAX CREDITS  600
               @ 3 credits/lead — ceiling, not a bill;
               credits are only charged when data is actually found.
```

Measured outcome on exactly this spec: 148 owner names, 48 owner emails, 54 business emails —
about 150 credits of the 600 ceiling.

### 2. The keyword multiplier — 5 keywords × 10 cities

```jsonc
"search": { "queries": [5 trades], "locations": [10 cities], "limit": 300 }
```

`limit` is a total cap per `/maps-search` task, not per pair. With an integer limit the engine
sends one request per keyword, so this is 5 requests × 300 = 1,500 leads. The ten cities share
each request's 300-lead budget — they do not multiply it. The lever is the keyword count.

| Enrichment | Credits/lead | Ceiling |
|---|---:|---:|
| business email only | 1 | 1,500 |
| owner email | 2 | 3,000 |
| owner email + business email | 3 | 4,500 |
| owner email + phone | 12 | 18,000 |
| all three | 13 | 19,500 |

### 3. Find ALL with a cap

```jsonc
"search": { "limit": "all" },
"enrich": { "want_email": true, "want_general_email": true, "max_leads": 2500 }
```

```
  LIMIT        all  (Find ALL mode — no cap)
  MAX LEADS    unbounded
  ENRICH       email, general_email | target: owner | cap 2500 leads
  MAX CREDITS  7,500
```

The scrape still collects the full census for free; only 2,500 leads are ever submitted to
`/enrich`. Without `max_leads`, the same spec prints `MAX CREDITS unbounded (Find ALL + enrich)` —
which is the signal to stop and add a cap.

### 4. Phones on, named decision maker

```jsonc
"search": { "queries": ["medical spa"], "locations": [4 cities], "limit": 300 },
"enrich": { "want_email": true, "want_phone": true, "want_general_email": false,
            "decision_maker_title": "Practice Manager", "max_leads": 400 }
```

4 pairs × 300 = 1,200 possible leads, capped at 400 for billing, at 2 + 10 = 12 credits/lead.

```
  MAX LEADS    1200
  ENRICH       email, phone | title: Practice Manager | cap 400 leads
  MAX CREDITS  4,800
```

### 5. Bulk CSV enrichment

```jsonc
{ "source": { "csv": "./inbox/apollo-export.csv" },
  "enrich": { "want_email": true, "want_general_email": true } }
```

CSV mode prices the file itself, after dedupe:

```
  ROWS         10,027 in file
               41 skipped (no business name)
  UNIQUE       9,860 after dedupe  (126 duplicate rows dropped)
  MAX CREDITS  29,580
               @ 3 credits/lead
```

One trap specific to this mode: the engine maps business-identity columns only and never reads
`owner_email` back in. Feed it a CSV whose rows were already enriched and it enriches them again,
and charges again. Strip rows where `enriched` is `yes` first.

### Ceiling by list size

| Leads | 1/lead | 2/lead | 3/lead | 12/lead | 13/lead |
|---:|---:|---:|---:|---:|---:|
| 100 | 100 | 200 | 300 | 1,200 | 1,300 |
| 200 | 200 | 400 | 600 | 2,400 | 2,600 |
| 500 | 500 | 1,000 | 1,500 | 6,000 | 6,500 |
| 1,000 | 1,000 | 2,000 | 3,000 | 12,000 | 13,000 |
| 2,500 | 2,500 | 5,000 | 7,500 | 30,000 | 32,500 |
| 5,000 | 5,000 | 10,000 | 15,000 | 60,000 | 65,000 |
| 15,000 | 15,000 | 30,000 | 45,000 | 180,000 | 195,000 |

Above a few hundred leads the column matters more than the row. Adding phones to an
email-plus-fallback job multiplies the ceiling by 4.3.

---

## Overriding the rates

Three environment variables replace the constants for a single invocation, which is how you align
the estimator with whatever your plan actually bills:

| Variable | Default | Replaces |
|---|---:|---|
| `LOCALPIPE_CREDITS_EMAIL` | 2 | Owner email cost |
| `LOCALPIPE_CREDITS_PHONE` | 10 | Owner phone cost |
| `LOCALPIPE_CREDITS_GENERAL_EMAIL` | 1 | Business email cost |

```bash
# Price the same job at the API-docs phone rate instead of the pricing-page rate
LOCALPIPE_CREDITS_PHONE=5 python3 engine/lp.py plan jobs/medspa-managers.json
```

```
  ENRICH       email, phone | title: Practice Manager | cap 400 leads
  MAX CREDITS  2,800
               @ 7 credits/lead — ceiling, not a bill;
```

Set them on `run` as well as `plan` if you want the run directory's `plan.json` to record the same
figures — the ceiling is recomputed at launch, not copied from your earlier `plan` call.

**Integers only.** All three are parsed with `int()`, so a fractional rate cannot be
expressed:

```
$ LOCALPIPE_CREDITS_GENERAL_EMAIL=0.25 python3 engine/lp.py plan jobs/x.json
ValueError: invalid literal for int() with base 10: '0.25'
```

If your plan really does bill fractional credits, either round up to `1` and accept a ceiling that
overstates by 4×, or change the constant in `engine/lp.py` to a float. Rounding up is the safer
default and is what the engine ships with.

The overrides change the estimate and nothing else. They do not change what the API charges.

---

## The plan block is the single source of truth

Before any run, `plan` is the only preview you get. It is free, offline, and instant.

```bash
python3 engine/lp.py plan jobs/<slug>.json
```

Read four lines, in this order:

| Line | What it tells you |
|---|---|
| `LIMIT` | A number, or `all`. `all` means Find ALL mode — no cap on leads. |
| `MAX LEADS` | `pairs × limit`. If this says `unbounded`, only `enrich.max_leads` stands between you and the whole market. |
| `ENRICH` | Which fields you asked for, the target role, and whether a `cap` is present. |
| `MAX CREDITS` | The ceiling. `unbounded (Find ALL + enrich)` means do not run it yet. |

Then read the `!` warnings, because a dropped filter is a cost event. The engine runs the search you
actually specified, so a mistyped filter key means you scrape and then enrich a much larger,
unfiltered list than you intended:

```
    ! 'is_claimed' is not a server-side filter and was dropped — use post_filters.is_claimed instead
    ! 'min_stars' is not a server-side filter and was dropped (valid: closes_after, has_phone, ...)
    ! has_phone:false excludes every listing WITH a phone — dropped
    ! low confidence: 'consultants' -> 'business management consultant' (confidence 0.82)
```

A low-confidence category is the most expensive warning in the list: it means you may be about to
scrape and enrich the wrong universe entirely.

When Claude Code is driving, the threshold in [`CLAUDE.md`](../../CLAUDE.md) is 1,000 credits — at or
below it, the job launches; above it or unbounded, the ceiling is shown and an explicit yes is
required first.

---

## Reconciling the estimate against your bill

The engine tells you what it found; LocalPipe tells you what it charged. Reconcile them yourself:

```bash
python3 scripts/preview_csv.py runs/<run>/results.csv
```

That prints hit counts per column. Multiply them by your plan's real rates and compare against the
usage log in the [app](https://app.localpipe.io/). If the two differ, your rates are not
the ones in the table above, and the environment variables are how you fix the estimator.

Two situations where a cancelled run still costs money:

- **`already_terminal` jobs have already run.** `cancel` reports its split
  (`{'cancelled': 1302, 'already_terminal': 3311, ...}`). Anything in `already_terminal` finished
  before your cancel landed, and any of those that found data has been charged. Cancelling early
  saves more than cancelling late — at 900 submissions a minute, jobs reach terminal state faster
  than it feels like they should.
- **A fresh run directory starts fresh.** The no-double-billing guarantee comes from
  `enrich_jobs.jsonl` inside one run directory. `resume` on that directory re-submits nothing. Point
  a *new* job at the same businesses and every one of them is submitted, and billed, again.

---

## Summary of what to trust

| Claim | Status |
|---|---|
| Scraping is free on all plans | LocalPipe-published |
| Credits are charged only when data is found | LocalPipe-published |
| Owner email 2 / owner phone 10 / business email 1 | Published per-item rates from the pricing section at localpipe.io |
| `MAX CREDITS` = billable leads × credits per lead | Verified from `engine/lp.py` |
| Real spend lands well below the ceiling | Observed on our runs; depends entirely on hit rate |
| Owner names draw from a plan allotment, not credits | True on subscription plans as we understand them; **confirm against your own plan** |
| Your actual bill | Only LocalPipe's usage log is authoritative |

---

**See also:** [how to control costs](../how-to/control-costs.md) ·
[job spec reference](job-spec.md) · [CLI reference](cli.md) ·
[enrich an existing CSV](../how-to/enrich-existing-csv.md) ·
[territory mapping playbook](../../playbooks/territory-mapping.md)
