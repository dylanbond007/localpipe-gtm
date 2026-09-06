# How to control costs

Scraping Google Maps is free on every plan. Enrichment is what you pay for, and you only pay when
the API actually finds something. Everything expensive in this repo therefore happens in one
phase — `enrich` — and every technique below is a way of making that phase see fewer leads, or
ask for cheaper fields.

The one rule that prevents every surprise bill: **read the plan block before you run anything.**
`plan` costs zero credits, touches no network, and prints the ceiling. If you skip it, the first
number you see is on your invoice.

---

## 1. Read the plan block

```bash
python3 engine/lp.py plan jobs/austin-plumbers.json
```

```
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

Four lines decide your spend. Read them in this order:

| Line | What to check |
|---|---|
| `LIMIT` | Is it a number or `all`? `all` means Find ALL mode — no cap on leads. |
| `MAX LEADS` | `requests × limit` (the API's own formula). If this says `unbounded`, only `enrich.max_leads` stands between you and the whole market. |
| `ENRICH` | Which fields you asked for, and whether a `cap` is present. |
| `MAX CREDITS` | `billable leads × credits per lead`. If it says `unbounded (Find ALL + enrich)`, do not run it. |

Also read the `!` warnings. A dropped filter is a cost event, not a cosmetic one — the engine runs
the search you actually specified, so a typo'd filter key means you scrape and then enrich a much
larger, unfiltered list:

```
    ! 'is_claimed' is not a server-side filter and was dropped — use post_filters.is_claimed instead
    ! 'min_stars' is not a server-side filter and was dropped (valid: closes_after, has_phone, ...)
    ! has_phone:false excludes every listing WITH a phone — dropped
```

Credit rates come from constants in `engine/lp.py`: 2 credits for `want_email`, 10 for
`want_phone`, 1 for `want_general_email` — the published per-item rates. The ceiling assumes
every field is found on every lead, which never happens, so the printed figure is deliberately
high — a ceiling that understates is worse than useless. If your plan bills at a different rate,
override the constants rather than doing mental arithmetic:

```bash
LOCALPIPE_CREDITS_PHONE=5 python3 engine/lp.py plan jobs/austin-plumbers.json
```

---

## 2. How `limit` actually sizes a job

`search.limit` is a **total cap per `/maps-search` task**, shared across every pair in that
request — not a per-pair budget. The API confirms this in its response with `limit_scope: "task"`,
and its own sizing formula is:

```
expected_max = number_of_requests × limit
```

The lever that multiplies cost is the **keyword count**, not the pair count. With an integer
`limit`, the engine sends one request per keyword (batching keywords into a shared-budget request
would starve the later ones — the budget is consumed in keyword order). Locations are batched up
to 25 per request and share that request's budget, so adding cities does **not** multiply the
ceiling.

```
5 keywords × 10 cities, limit 300
  → 5 requests (one per keyword, 10 cities batched into each)
  → 5 × 300 = 1,500 leads
```

That job, with owner email, owner phone and business email all switched on:

```
  BATCHING     50 keyword x location pairs -> 5 /maps-search request(s)
  LIMIT        300 per request (shared task cap across its pairs)
  MAX LEADS    1500  (5 requests x 300)
  ENRICH       name, owner_email, phone, business_email | target: owner
  MAX CREDITS  19,500
               @ 13 credits/lead — ceiling, not a bill;
```

The surprise is usually the other direction from what people expect: `"limit": 300` across ten
cities does **not** give you 300 per city — the 300 is shared across all ten. If you want ~N per
city, raise `limit` (roughly `N × cities`) or use `"limit": "all"` for full coverage. Read
`sub_query_breakdown` in the completed scrape to see whether a thin city was truncated
(`truncated: true` — raise the limit) or genuinely empty (`found: 0`).

Two ways to control spend: raise or lower `limit` to trade coverage against cost, or keep the
coverage and cap enrichment with `enrich.max_leads`, covered next.

---

## 3. Decision table: list size × enrichment settings

Ceiling credits, computed the way the engine computes them (`billable leads × credits per lead`).
Find the row for your `MAX LEADS` and the column for your enrichment settings.

| Leads | `want_general_email` only (1/lead) | `want_email` (2/lead) | `want_email` + `want_general_email` (3/lead) | `want_email` + `want_phone` (12/lead) | all three (13/lead) |
|---:|---:|---:|---:|---:|---:|
| 100 | 100 | 200 | 300 | 1,200 | 1,300 |
| 200 | 200 | 400 | 600 | 2,400 | 2,600 |
| 500 | 500 | 1,000 | 1,500 | 6,000 | 6,500 |
| 1,000 | 1,000 | 2,000 | 3,000 | 12,000 | 13,000 |
| 2,500 | 2,500 | 5,000 | 7,500 | 30,000 | 32,500 |
| 5,000 | 5,000 | 10,000 | 15,000 | 60,000 | 65,000 |
| 15,000 | 15,000 | 30,000 | 45,000 | 180,000 | 195,000 |

The column you pick matters more than the row for anything above a few hundred leads. Moving from
`want_email + want_general_email` to the same plus phones multiplies the ceiling by 4.3.

`enrich.enabled: false` costs nothing at all — the plan block prints `ENRICH disabled (scrape
only)` and no credit line, because there is nothing to charge for.

---

## 4. Cap the spend with `enrich.max_leads`

`enrich.max_leads` is a hard ceiling on how many leads get submitted for enrichment. It is the
only thing that makes a Find ALL job costable:

```jsonc
"search": { "limit": "all" },
"enrich": { "enabled": true, "want_email": true, "want_general_email": true, "max_leads": 2500 }
```

```
  LIMIT        all  (Find ALL mode — no cap)
  MAX LEADS    unbounded
  ENRICH       email, general_email | target: owner | cap 2500 leads
  MAX CREDITS  7,500
```

The scrape still finds everything — it is free, and the full census lands in `leads.jsonl` and in
`results.csv` — but only 2,500 leads are ever submitted to `/enrich`.

**The engine does not trim silently.** When the cap bites, `run.log` says so in the loudest terms
it has:

```
ENRICH  ! CAPPED at 2500 of 8431 leads by enrich.max_leads — 5931 lead(s) NOT enriched
```

Two things to know about how the cap selects. It keeps the **first** N leads after post-filtering,
in the order the scrape wrote them, which is task-completion order — so on a multi-city job the
budget is spent on whichever cities returned first, not spread evenly across the metro. If even
coverage matters more than depth, raise `limit` for more per keyword instead of using a cap. And the truncated leads
are not lost: they are in `results.csv` with `enriched` set to `no`, ready to feed back through
[CSV mode](enrich-existing-csv.md) later.

---

## 5. Run a pilot before a sweep

Never let the first run of a vertical be the big one. Hit rates vary enormously by category and
geography, and one cheap city tells you what the sweep will actually yield.

```bash
# Pilot: one city, 200 leads, ~600 credit ceiling
python3 engine/lp.py plan jobs/pilot-austin-plumbers.json
python3 engine/lp.py run  jobs/pilot-austin-plumbers.json --detach
python3 engine/lp.py status

# Then measure what you got
python3 scripts/preview_csv.py runs/austin-plumbers-20260819-101500/results.csv
```

Our own pilot of exactly this shape — 200 Austin plumbers, `has_website: true`, owner email with
business-email fallback — returned 148 owner names (74%), 48 verified owner emails (24%), 54
business emails (27%), 102 leads with some email (51%). Runtime was about 27 minutes, of which 14
was the Maps scrape.

Now do the extrapolation before you commit. That run's ceiling was 600 credits. The credits
actually consumed were roughly `48 × 2 + 54 × 1 = 150` — about a quarter of the ceiling. If your
pilot lands near those rates, a 5,000-lead sweep with the same settings has a 15,000-credit
ceiling and a plausible actual spend nearer 3,700. If your pilot comes back at 5% owner email,
you have learned that for 600 credits instead of 15,000, and you should change vertical, change
filters, or accept business emails as the primary result.

---

## 6. Cut the list before you pay: `post_filters` and `require_website`

The API's server-side `filters` are free — excluded listings never reach you, so you never pay for
them. Use them first and use them hard: `min_rating`, `min_reviews`, `has_website`, `radius_km`
and the rest are in [the job spec reference](../reference/job-spec.md).

Some fields the API returns but cannot filter on. Those go in `post_filters`, which the engine
applies **after the scrape and before enrichment** — the leads are already on disk for free, and
excluding them there saves the expensive part:

```jsonc
"post_filters": {
  "is_claimed": false,
  "require_phone": true,
  "exclude_name_contains": ["Aspen Dental", "Heartland"],
  "include_name_contains": [],
  "exclude_categories": ["supply"]
}
```

The run log accounts for every exclusion:

```
  post_filter is_claimed=False: 312 of 1204 kept
  post_filter require_phone: 298 of 312 kept
  post_filters: 1204 -> 298 leads (906 excluded before spending any credits)
```

At 3 credits per lead, those 906 exclusions are 2,718 credits that were never at risk.

`enrich.require_website: true` is the same idea aimed at yield rather than fit. Enrichment works by
finding the owner behind a business, and a business with no web presence gives it much less to work
with. Dropping no-website leads before submission raises your hit rate per credit spent:

```
ENRICH  require_website=true dropped 214 lead(s) without a site
```

Do not combine it with `filters.has_website: false` — that pair would discard every single lead
after paying for the scrape, so the engine detects the contradiction, warns, and forces
`require_website` back to `false`.

One honest limitation: **`plan` does not know how much `post_filters` or `require_website` will
remove.** The ceiling is computed from `pairs × limit` alone. Those savings are real but they show
up in `run.log`, not in the plan block.

---

## 7. The two-phase pattern: census for free, enrich the segment

The strongest cost control in the repo is refusing to decide who to enrich until you have seen the
market. Scraping is free, so take the whole census first.

**Phase one — map the market, spend nothing:**

```jsonc
{
  "name": "tx-trades-census",
  "search": {
    "queries": ["plumber", "hvac contractor", "electrician", "roofer", "landscaper"],
    "locations": ["Houston, TX", "San Antonio, TX", "Dallas, TX", "Austin, TX", "Fort Worth, TX"],
    "limit": "all"
  },
  "enrich": { "enabled": false }
}
```

```
  LIMIT        all  (Find ALL mode — no cap)
  MAX LEADS    unbounded
  ENRICH       disabled (scrape only)
```

No `MAX CREDITS` line, because there is no spend. You get `results.csv` with names, websites,
phones, ratings, review counts, categories and claim status for every business the API can see.

**Phase two — enrich only the slice worth paying for.** Cut the census down in a spreadsheet, or
with any tool you like, then point a CSV-mode job at the survivors:

```jsonc
{
  "name": "tx-trades-enrich-top",
  "source": { "csv": "./inbox/tx-trades-shortlist.csv" },
  "enrich": { "enabled": true, "want_email": true, "want_general_email": true, "max_leads": 2000 }
}
```

CSV mode gives you a per-row plan block before spending — rows in file, unique after dedupe, how
many lack a website, and the credit ceiling on exactly that list. Full details in
[enrich an existing CSV](enrich-existing-csv.md).

One warning specific to this pattern. The engine maps CSV columns onto business identity fields
only — name, website, address, place ID and so on. It does **not** read `owner_email` or any other
enrichment column back in, so if you feed it a CSV whose rows were already enriched, it will
enrich them again and charge you again. Only send phase-two CSVs that came from a phase-one run
with enrichment disabled, or strip out rows where `enriched` is `yes` first.

---

## 8. Phones are the expensive decision

`want_phone` costs 10 credits against 2 for `want_email` — five times the price of the next most
expensive field, and enough to dominate any ceiling it appears in. Look at the same 1,000-lead
list under each setting:

| Setting | Credits/lead | Ceiling on 1,000 leads |
|---|---:|---:|
| `want_email` + `want_general_email` | 3 | 3,000 |
| the same, plus `want_phone` | 13 | 13,000 |

The comparison that actually matters is cost per result, not cost per lead, because credits are
charged only on a find. LocalPipe reports a platform-wide owner-phone rate of about 20% against
60% for combined email. Applying those published rates as arithmetic: an owner phone costs roughly
10 credits per number you receive, while an owner email at a 24% hit rate — the figure our own
Austin run measured — costs roughly 8 credits per address. On a per-result basis the gap is
narrower than the sticker price suggests, but the absolute ceiling is still 4.3× larger, and the
ceiling is what your account has to be able to absorb.

Turn phones on when the mechanism justifies it: a high-ticket offer where one closed deal pays for
the entire list, a vertical where owners do not read email, or a follow-up pass on leads that
already converted to a reply. Turn them off for volume email prospecting, where you are optimizing
for coverage per credit and 60% email beats 20% phone every time.

A cheaper middle path: run the list with email only, then run a **second, small** CSV-mode job
with `want_phone: true` over just the businesses that engaged. You pay 10 credits each on dozens of
leads instead of thousands.

Before dialing anything, read [compliance and deliverability](../explanation/compliance.md) —
mobile numbers carry TCPA exposure that email does not.

---

## 9. Stop a run in flight

If a run is spending more than you meant it to, cancel it. Partial results survive.

```bash
eval "$(grep -h '^export LOCALPIPE_API_KEY=' ~/.zshrc | tail -1)" && \
  python3 engine/lp.py cancel runs/tx-trades-20260819-101500
```

Cancel needs the key because it calls the API, so use the same prefix you use to launch. With no
run directory it targets the newest run. It cancels in-flight scrape tasks, cancels outstanding
enrichment jobs in batches of 100, kills the local runner process, and reports what happened:

```
CANCEL  enrich batch of 100: {'cancelled': 78, 'already_terminal': 22, 'not_found': 0, 'failed': 0}
CANCEL  totals across 4613 job(s): {'cancelled': 1302, 'already_terminal': 3311, ...}
CANCEL  done — partial results are preserved and still retrievable
```

Read that split honestly. `cancelled` jobs will not be billed. `already_terminal` jobs finished
before your cancel landed, and any of them that found data has been charged. Cancelling early
saves more than cancelling late, and a 10,000-row submission at 900 requests per minute reaches
terminal state faster than it feels like it should.

Then recover the work you already paid for:

```bash
python3 engine/lp.py csv runs/tx-trades-20260819-101500
```

That re-emits `results.csv` from every enrichment that completed before the cancel. Nothing is
stranded, and `resume` can pick the run back up later without resubmitting anything already done —
the engine writes each phase to disk before advancing, so it never double-bills.

---

## 10. Why the ceiling always overstates

`MAX CREDITS` is a worst case, deliberately. Five separate effects push actual spend below it:

1. **Credits are charged only on a find.** A lead whose owner cannot be identified costs nothing.
   At the hit rates our Austin run measured, the email-plus-fallback configuration consumed about
   a quarter of its ceiling.
2. **`general_email_fallback_only` is ignored by the estimate.** The ceiling assumes every single
   lead falls back to a business email lookup, which only happens when the owner email misses.
3. **Per-pair limits are ceilings too.** `limit: 300` in a city with 90 plumbers returns 90.
4. **Dedupe removes the overlap.** Neighboring suburbs return many of the same businesses; the
   plan counts them all.
5. **Post-filters and `require_website` are invisible to the plan.** They can remove most of a list
   at run time and the ceiling will not have known.

Treat `MAX CREDITS` as the number your balance must be able to survive, not the number you expect
to pay. That is exactly the number worth checking before you press go.

---

## Checklist before any run above a few hundred credits

1. `python3 engine/lp.py plan jobs/<slug>.json` — free, and the only preview you get.
2. Confirm `MAX LEADS` is a number, not `unbounded`.
3. Confirm no `!` warnings about dropped filters or low-confidence categories.
4. Confirm `enrich.max_leads` is set if `limit` is `"all"`.
5. Confirm `want_phone` is off unless you decided it was worth 10 credits a lead.
6. Push every filter you can server-side; push the rest into `post_filters`.
7. Pilot one city first if this vertical is new to you.
8. Launch with `--detach`, poll with `status`, and know that `cancel` preserves partials.

---

**See also:** [job spec reference](../reference/job-spec.md) ·
[credits reference](../reference/credits.md) · [CLI reference](../reference/cli.md) ·
[enrich an existing CSV](enrich-existing-csv.md) · [troubleshooting](troubleshooting.md) ·
[territory mapping playbook](../../playbooks/territory-mapping.md)
