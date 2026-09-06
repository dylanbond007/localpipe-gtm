# Reference: the job spec

A job spec is a single JSON file describing one lead-generation run. It lives in `jobs/`, is read
by `engine/lp.py`, and is copied verbatim into the run directory as `job.json` so a run can always
be resumed or explained after the fact.

This page documents every field the engine actually reads, its type, its default, and what the code
does with it. Behaviour described here was taken from `engine/lp.py` — specifically `load_job`,
`build_plan`, `apply_post_filters`, `phase_enrich_submit` and `phase_output`.

Related: [CLI reference](cli.md) · [credits reference](credits.md) ·
[controlling costs](../how-to/control-costs.md) · [architecture](../explanation/architecture.md)

---

## The two modes

A spec runs in exactly one of two modes, decided by which block is present.

| Mode | Trigger | What happens |
|---|---|---|
| **search** | `search.queries` + `search.locations` | Batched `/maps-search`, poll, paginate, dedupe, then enrich |
| **csv** | `source.csv` | The scrape is skipped entirely; rows are ingested from a file and enriched |

`source.csv` takes precedence. If a spec contains both `source.csv` and `search`, `load_job` sets
`search` to `null` and the search block is never used — including its filters. There is no warning
for this; check the `SOURCE` line in the plan block if you are unsure which mode you are in.

A spec with neither exits immediately with:

```
Job needs search.queries and search.locations (or source.csv).
```

---

## Top level

| Field | Type | Default | Description |
|---|---|---|---|
| `name` | string | derived | Run slug. Search mode derives `slugify("<first query>-<first location>")`; CSV mode derives `slugify(basename(source.csv))`. Slugified again on use: lowercased, non-alphanumerics collapsed to `-`, truncated to 60 characters. |
| `search` | object | — | Search-mode block. See [search](#search). Required unless `source.csv` is set. |
| `source` | object | — | CSV-mode block. See [source](#source). |
| `dedupe` | bool | `true` | Drop duplicate leads by [lead key](#the-lead-key) during the scrape or CSV ingest. |
| `post_filters` | object | `{}` | Client-side filters applied after the scrape and before enrichment. See [post_filters](#post_filters-client-side). |
| `enrich` | object | `DEFAULT_ENRICH` | Enrichment settings. Merged over the defaults key by key. See [enrich](#enrich). |

Unrecognized top-level keys are ignored silently. The bundled examples in `jobs/examples/` use a
`_comment` key for exactly this reason — it is a convention, not a feature.

The run directory is `runs/<slugified name>-<YYYYmmdd-HHMMSS>/`. Names are not required to be
unique; the timestamp keeps runs apart.

### The lead key

Deduplication, the enrichment resume check, and the merge back into `results.csv` all key on the
same value, computed by `lead_key`:

1. `place_id`, if the lead has a non-blank one.
2. Otherwise `"<name>|<full_address>"`, both lowercased.

Two leads with the same key are treated as the same business. This matters in CSV mode, where a
file with no `Google Place ID` column falls back to name plus address — rows whose address column
is blank collide on name alone.

---

## `search`

Only present in search mode. Every key is optional except `queries` and `locations`.

| Field | Type | Default | Description |
|---|---|---|---|
| `queries` | list[string] \| string | required | Plain-English business terms. A bare string is wrapped into a one-element list. Blank entries are stripped. The alias `query` is accepted. |
| `locations` | list[string] \| string | required | City + state, ZIP/postcode, state, or country. A bare string is wrapped into a list. Blank entries are stripped. The alias `location` is accepted. |
| `limit` | integer \| `"all"` \| `null` | `"all"` | Total leads **per `/maps-search` task** (API returns `limit_scope: "task"`), shared across the pairs in a request — not per-pair. `"all"` and `null` mean Find ALL. |
| `filters` | object | `{}` | Server-side filters. See [search.filters](#searchfilters-server-side). |
| `relevance_filter` | `"off"` \| `"moderate"` \| `"strict"` | `"off"` | Passed to `/get-scrape-results` on every poll and every page. Useful for broad terms like "consulting" that match loosely. Not validated by the engine — an unknown value is sent to the API as-is. |
| `resolve_categories` | bool | `true` | Resolve each query against Google's category taxonomy before submitting. `false` sends your wording through verbatim. |

### `limit` is a per-task cap, not per-pair

`limit` is a **total budget per `/maps-search` task**, shared across every pair in that request —
the API confirms this by returning `limit_scope: "task"`. With an integer `limit` the engine sends
**one request per keyword** (batching keywords into a shared-budget request would starve the later
ones, since the budget is consumed in keyword order), so the ceiling is `requests × limit`.
Locations batch up to 25 per request and share the budget, so cities do not multiply it:

```
BATCHING     50 keyword x location pairs -> 5 /maps-search request(s)
LIMIT        300 per request (shared task cap across its pairs)
MAX LEADS    1500  (5 requests x 300)
```

The common surprise runs opposite to intuition: `"limit": 300` across ten cities gives 300 shared
across all ten, not 300 each. For ~N per city, set `limit ≈ N × cities`, or use `"limit": "all"`.

Under Find ALL (`"all"` or `null`) the plan prints `MAX LEADS unbounded` and, if enrichment is on
with no `enrich.max_leads`, `MAX CREDITS unbounded (Find ALL + enrich)`. There is no server-side
ceiling in that configuration; `enrich.max_leads` is the only hard stop.

### Category resolution

With `resolve_categories: true` the engine calls `categories.resolve(term, k=4)` and keeps **only
the single best match** for each query term. Duplicate resolutions collapse, so `["plumber",
"plumbers"]` becomes one category, one search. If the best match scores below `0.90` the plan
block prints a low-confidence warning with alternatives:

```
  ! low confidence: 'consultants' -> 'business management consultant' (confidence 0.82);
    alternatives: ['consultant', 'marketing consultant', 'image consultant']
```

Resolve wrong and you scrape the wrong universe, so check that line before running. To see
resolution without writing a spec:

```bash
python3 engine/categories.py resolve "med spas" "roofers"
python3 engine/categories.py expand "restaurant"
python3 engine/categories.py grep "roof"
```

If you need several related categories, list them explicitly in `queries` — resolution never
expands one term into many.

### Batching

`query` and `location` are arrays on the API. The engine chunks them into the minimum number of
requests, and the keyword chunk size depends on `limit`:

- **Find ALL** (`"all"`/`null`): keywords batch up to 5 per request (no shared budget to split).
  Seven keywords across sixty cities is 2 keyword-batches × 3 location-batches = 6 requests.
- **Integer `limit`**: one keyword per request, so its full budget isn't consumed by earlier
  keywords. Seven keywords across sixty cities is 7 × 3 = 21 requests.

Locations always batch up to 25 per request. You never write a loop, and you should never be
tempted to — see rule 1 in [`CLAUDE.md`](../../CLAUDE.md).

---

## `search.filters` (server-side)

These are applied by the API during the scrape. Excluded listings are never returned, never
enriched, and never billed. This is the cheap place to filter.

`VALID_FILTERS` in `engine/lp.py` is the complete list. Values are passed through untouched — the
engine does not coerce types or range-check them, so the API's own validation is what you get.

| Field | Type | Default | Description |
|---|---|---|---|
| `min_rating` | number | none | Minimum Google star rating, e.g. `4.0`. Listings with no rating are excluded by the API. |
| `max_rating` | number | none | Maximum star rating. The reputation-management play is `max_rating` plus `min_reviews`. |
| `min_reviews` | integer | none | Minimum review count. The cheapest proxy for "this business is real and active". |
| `max_reviews` | integer | none | Maximum review count. |
| `has_website` | bool | none | `true` keeps only listings with a website; `false` keeps only listings without one. |
| `has_phone` | bool | none | `true` keeps only listings with a phone. **Never pass `false`** — see below. |
| `price_level` | integer | none | Google price tier, `1`–`4`. Only meaningful for categories Google prices. |
| `opens_before` | string | none | Opening-time bound, as accepted by the API. |
| `closes_after` | string | none | Closing-time bound, as accepted by the API. |
| `radius_km` | integer | `25` (API-side) | Search radius, 5–80. **Applies only to ZIP/postcode locations.** Ignored for city, state and country locations. |

### Unknown keys are dropped, loudly

Any key not in `VALID_FILTERS` is removed from the payload and reported in the plan block:

```
  ! 'is_claimed' is not a server-side filter and was dropped — use post_filters.is_claimed instead
  ! 'min_stars' is not a server-side filter and was dropped (valid: closes_after, has_phone, ...)
```

The reason the engine is noisy about this: a silently dropped filter runs a full unfiltered scrape
you did not ask for, and then enriches all of it. If a key has a client-side equivalent, the
warning names it.

`is_claimed` is the common case. It is a returned field, not a filterable one. Put it in
`post_filters`.

### The `has_phone: false` trap

`has_phone: false` does not mean "listings with no phone". On this API it excludes every listing
that **has** a phone, which for most categories is nearly the entire result set. `load_job` strips
it and says so:

```
  ! has_phone:false excludes every listing WITH a phone — dropped
```

If you genuinely want no-phone listings, scrape without the filter and use
`post_filters.require_phone` in reverse — that is, don't; there is no client-side "must not have a
phone" filter today.

### The `has_website: false` contradiction

`filters.has_website: false` scrapes only businesses without a site.
`enrich.require_website: true` discards leads without a site before enrichment. Together they
delete 100% of the run after the scrape has already happened. `load_job` detects this and warns:

```
  ! has_website:false + enrich.require_website:true would discard EVERY lead
    — forcing require_website:false
```

The override takes effect — `require_website` is forced to `false` in the job that actually runs,
so the scrape is not wasted. Still worth fixing the spec: the warning means it contradicted
itself, and relying on a rescue is a bad habit.

---

## `post_filters` (client-side)

Fields the API returns but cannot filter on. `apply_post_filters` runs them **after the scrape and
before enrichment**, so excluded leads still cost zero credits — they just cost scrape time, which
is free.

`POST_FILTER_KEYS` in `engine/lp.py` is the complete list. Unknown keys here are ignored silently;
there is no warning, unlike server-side filters.

| Field | Type | Default | Description |
|---|---|---|---|
| `is_claimed` | bool | unset | Keep only leads whose claimed state equals this value. `false` finds unclaimed Google Business Profiles. Presence-checked, so `false` is honoured. |
| `require_phone` | bool | `false` | When truthy, keep only leads with a non-blank `phone`. A falsy value is a no-op — this filter cannot be inverted. |
| `exclude_name_contains` | list[string] | `[]` | Drop leads whose `name` contains any of these substrings. Case-insensitive. The franchise/chain filter. |
| `include_name_contains` | list[string] | `[]` | Keep only leads whose `name` contains at least one of these substrings. Case-insensitive. |
| `exclude_categories` | list[string] | `[]` | Drop leads whose `matched_category` contains any of these substrings. Case-insensitive. |

They apply in that order, and each step logs its own before/after count:

```
  post_filter is_claimed=False: 214 of 1180 kept
  post_filter exclude_name_contains ['roto-rooter', 'benjamin franklin']: 198 of 214 kept
  post_filters: 1180 -> 198 leads (982 excluded before spending any credits)
```

### Two behaviours worth knowing

**`is_claimed` treats missing as false.** A lead with no `is_claimed` field, or a string that is
not `"true"`/`"yes"`/`"1"`, counts as unclaimed. `is_claimed: true` therefore drops leads whose
claimed state the scrape did not report.

**Post-filters do not shrink `results.csv`.** They control what gets *enriched*, not what gets
written. `phase_output` iterates every lead in `leads.jsonl` and marks each row `enriched=yes` or
`enriched=no`. A filtered-out lead still appears in the CSV, with blank enrichment columns. Filter
on the `enriched` column downstream, or use `scripts/preview_csv.py` to see the split.

**Post-filters are skipped entirely when `enrich.enabled` is `false`.** They live inside
`phase_enrich_submit`, which a scrape-only run never reaches. A census run with post-filters
produces an unfiltered CSV.

---

## `enrich`

Merged over `DEFAULT_ENRICH` key by key, so a partial block is fine — anything you omit takes the
default below.

| Field | Type | Default | Description |
|---|---|---|---|
| `enabled` | bool | `true` | `false` skips enrichment, post-filters, `require_website` and `max_leads` entirely, and writes a scrape-only CSV with empty enrichment columns. Costs nothing. |
| `want_name` | bool | `true` | Request owner/decision-maker name discovery. Returned as `owner_name` (+ `owner_first_name`, `owner_last_name`). Set `false` for a **business-email-only** run: name discovery is skipped, no owner-name allowance is charged, and `want_email` is forced off (owner emails require a name). The engine mirrors this in the cost ceiling — a `want_name: false` run costs only the 1-credit `business_email`. |
| `want_email` | bool | `true` | Request the owner's personal email. Returned as `owner_email`, and **verified**. 2 credits when found. Requires `want_name: true` (the default). |
| `want_phone` | bool | `false` | Request the owner's direct phone. Returned as `owner_phone`. 10 credits when found — the most expensive field by a wide margin. Turn it on only when asked for. |
| `want_general_email` | bool | `true` | Request the business's public email. Returned as `business_email`, and **unverified** on credit-based plans. 1 credit when found. |
| `general_email_fallback_only` | bool | `true` | Only look for the business email when no owner email was found. Set `false` to always collect both. |
| `decision_maker_title` | string \| null | `null` | Target a named role instead of the owner, e.g. `"Practice Manager"`. Sent only when non-null. |
| `require_website` | bool | `false` | Drop leads with no website before enrichment. Cheaper and higher-yield, at the cost of coverage. |
| `max_leads` | integer \| null | `null` | Hard cap on the number of leads submitted for enrichment. `null` means no cap. |

### What actually gets sent

For each lead the engine POSTs one `/enrich` call with `business_name`, the four `want_*` /
`general_email_fallback_only` booleans, and `clay_row_id` set to the lead key (which is how the
result is matched back). `business_website` is included when the lead has one, `business_location`
is set from `full_address` or, failing that, `city`, and `decision_maker_title` is included only
when set. Submission count must equal lead count; a mismatch logs `!! COUNT MISMATCH` and the run
should be `resume`d rather than reported as complete.

### Order of operations before submission

1. `post_filters`
2. `require_website`
3. `max_leads` truncation
4. Skip anything already in `enrich_jobs.jsonl` (this is what makes `resume` free of double-billing)

### `max_leads` truncation

The cap is applied with a plain slice — the **first** N leads in scrape or ingest order survive,
and the rest are discarded, not queued for later. The order is the order the API returned them, so
it is not a ranking. The engine says so loudly:

```
ENRICH  ! CAPPED at 1000 of 2417 leads by enrich.max_leads — 1417 lead(s) NOT enriched
```

The discarded leads still appear in `results.csv` with `enriched=no`. To enrich them later, re-run
with a higher cap — the resume check is keyed on the lead key, so previously enriched leads are
skipped rather than re-billed only within the same run directory; a fresh run directory starts
fresh.

### Cost ceiling arithmetic

`build_plan` computes a per-lead ceiling and multiplies:

```
credits_per_lead = 2·want_email + 10·want_phone + 1·want_general_email
max_credits      = billable_leads × credits_per_lead
```

`billable_leads` is `min(max_leads_from_search, enrich.max_leads)` when both exist, whichever one
exists alone, or `None` when neither does — Find ALL with no cap is genuinely unbounded and the
plan prints `unbounded` rather than a number.

Two deliberate conservatisms: the ceiling assumes every lead falls back to a business email even
when `general_email_fallback_only` is `true`, and the per-field costs use the published rate
published by any official LocalPipe source. It is a ceiling, not a bill — **credits are charged
only when data is actually found**, and scraping is free on all plans. The ceiling also cannot
account for `require_website` or `post_filters`, since neither is knowable until the scrape has
run; real spend on a filtered job is usually well below the printed number.

Per-field costs can be overridden for a run with `LOCALPIPE_CREDITS_EMAIL`,
`LOCALPIPE_CREDITS_PHONE` and `LOCALPIPE_CREDITS_GENERAL_EMAIL`. See [credits.md](credits.md).

---

## `source`

CSV mode. Enriches a list you already have and never touches `/maps-search`.

| Field | Type | Default | Description |
|---|---|---|---|
| `csv` | string | required | Path to the input CSV. `~` is expanded. Relative paths resolve against your current working directory. A missing file exits immediately with `source.csv not found: <path>`. |

`dedupe`, `post_filters` and `enrich` all behave exactly as in search mode. `search` is ignored.

### Header mapping

Headers are normalized (lowercased, non-alphanumerics collapsed to `_`) and matched against a
lookup table, so LocalPipe's Title Case exports, a prior `results.csv`, and most third-party
exports all load without editing. The first column matching a given internal field wins; later
duplicates are ignored.

| Internal field | Accepted headers |
|---|---|
| `name` | Business Name, Name, Company, Company Name |
| `website` | Website, Business Website, URL, Domain |
| `full_address` | Address, Full Address, Street Address, Business Location |
| `city` | City |
| `state` | State, Province |
| `zip` | Zip, Zip Code, Postal Code |
| `phone` | Phone, Phone Number |
| `rating` | Rating |
| `review_count` | Review Count, Reviews |
| `matched_category` | Business Type, Matched Category, Category |
| `types` | Types |
| `price_level` | Price Level |
| `place_id` | Google Place ID, Place ID |
| `business_id` | Google Business ID, Business ID |
| `latitude` / `longitude` | Latitude, Longitude |
| `is_claimed` | Claimed, Is Claimed |

Rules the ingest applies:

- A row with no business name **cannot** be enriched and is skipped. The count is reported in the
  plan block and in `run.log`.
- If `full_address` is absent, it is synthesized from `city` and `state` so `/enrich` still has a
  location to work with.
- Empty cells are dropped rather than stored as empty strings.
- Unmapped columns are ignored and do not survive into `results.csv`.

`plan` on a CSV job reports the row count, skipped rows, unique rows after dedupe, how many rows
have no website, which internal fields were mapped, and an estimated submission time at the
engine's 900 requests/minute throttle.

---

## Worked examples

### 1. Search mode, bounded pilot

The cheapest way to test a vertical before committing. One city, a hard 200-lead cap on both the
scrape and the enrichment, business email only as a fallback.

```json
{
  "name": "austin-plumbers",
  "search": {
    "queries": ["plumbers"],
    "locations": ["Austin, TX"],
    "limit": 200,
    "filters": { "has_website": true }
  },
  "dedupe": true,
  "enrich": {
    "enabled": true,
    "want_email": true,
    "want_phone": false,
    "want_general_email": true,
    "general_email_fallback_only": true,
    "max_leads": 200
  }
}
```

Ceiling: 200 leads × 3 credits = 600. This exact spec was run in production and returned 200
leads, 148 owner names (74%), 48 verified owner emails (24%), 54 business emails (27%) — 102 leads
with some email address (51%). Runtime about 27 minutes, roughly 14 of which was the Maps scrape.

### 2. Search mode, full metro coverage

Five trades across nine suburbs is 45 keyword × location pairs, which the engine batches into a
single `/maps-search` request. Find ALL mode with an explicit credit cap, because unbounded plus
enrichment has no ceiling.

```json
{
  "name": "phoenix-metro-trades",
  "search": {
    "queries": ["plumber", "hvac contractor", "electrician", "roofer", "landscaper"],
    "locations": [
      "Phoenix, AZ", "Scottsdale, AZ", "Tempe, AZ", "Mesa, AZ", "Chandler, AZ",
      "Gilbert, AZ", "Glendale, AZ", "Peoria, AZ", "Surprise, AZ"
    ],
    "limit": "all",
    "filters": { "min_rating": 4.0, "has_website": true }
  },
  "dedupe": true,
  "enrich": {
    "enabled": true,
    "want_email": true,
    "want_general_email": true,
    "general_email_fallback_only": true,
    "max_leads": 2500
  }
}
```

Without `max_leads`, `plan` would print `MAX CREDITS unbounded`. With it, the ceiling is
2,500 × 3 = 7,500 credits.

### 3. Client-side post-filters

Unclaimed listings, franchises removed, phone required. None of the three can be expressed as a
server-side filter, so all three go in `post_filters` and are applied before a single credit is
spent.

```json
{
  "name": "denver-dentists-unclaimed",
  "search": {
    "queries": ["dentist"],
    "locations": ["Denver, CO", "Aurora, CO", "Lakewood, CO"],
    "limit": "all",
    "filters": { "min_reviews": 5 }
  },
  "post_filters": {
    "is_claimed": false,
    "require_phone": true,
    "exclude_name_contains": ["aspen dental", "comfort dental", "western dental"],
    "exclude_categories": ["dental laboratory", "dental supply store"]
  },
  "dedupe": true,
  "enrich": {
    "enabled": true,
    "want_email": true,
    "want_general_email": true,
    "general_email_fallback_only": true,
    "max_leads": 400
  }
}
```

Remember that the excluded leads still appear in `results.csv` with `enriched=no`. The filtering
saved the credits, not the rows.

### 4. A named role instead of the owner

`decision_maker_title` targets whoever holds the budget. In multi-provider practices that is
rarely the owner. This spec also turns phones on, which is the expensive choice — 12 credits per
lead instead of 2.

```json
{
  "name": "medspa-practice-managers",
  "search": {
    "queries": ["medical spa"],
    "locations": ["Miami, FL", "Fort Lauderdale, FL", "Boca Raton, FL", "West Palm Beach, FL"],
    "limit": 300,
    "filters": { "min_rating": 4.0, "min_reviews": 25, "has_website": true }
  },
  "dedupe": true,
  "enrich": {
    "enabled": true,
    "want_email": true,
    "want_phone": true,
    "want_general_email": false,
    "decision_maker_title": "Practice Manager",
    "require_website": true,
    "max_leads": 400
  }
}
```

Ceiling: 400 × (2 + 10) = 4,800 credits. Well above the 1,000-credit auto-run threshold, so this
one gets shown and confirmed before launching.

### 5. CSV mode

No `search` block at all. Any export with a business-name column works.

```json
{
  "name": "enrich-apollo-export",
  "source": { "csv": "./inbox/apollo-export.csv" },
  "dedupe": true,
  "enrich": {
    "enabled": true,
    "want_email": true,
    "want_phone": false,
    "want_general_email": true,
    "general_email_fallback_only": true,
    "max_leads": null
  }
}
```

`plan` reports exactly what it found in the file before anything is submitted:

```
  JOB          enrich-apollo-export
  SOURCE       apollo-export.csv
  ROWS         10,027 in file
               41 skipped (no business name)
  UNIQUE       9,860 after dedupe  (126 duplicate rows dropped)
  NO WEBSITE   1,204 (enriched via name + location lookup)
  MAPPED       city, full_address, name, phone, state, website
  THROTTLE     900/min -> ~11 min to submit all 9,860
```

### 6. Census only, no enrichment

`enrich.enabled: false` costs nothing at all — scraping is free on every plan. Use it to size a
market before deciding what to pay to enrich. Note that post-filters and `require_website` do not
run in this mode, so the CSV is the raw scrape.

```json
{
  "name": "tx-hvac-census",
  "search": {
    "queries": ["hvac contractor"],
    "locations": [
      "Houston, TX", "San Antonio, TX", "Dallas, TX", "Austin, TX", "Fort Worth, TX",
      "El Paso, TX", "Arlington, TX", "Corpus Christi, TX", "Plano, TX", "Laredo, TX"
    ],
    "limit": "all"
  },
  "dedupe": true,
  "enrich": { "enabled": false }
}
```

---

## Validation summary

What the engine checks, and what it does not.

| Condition | Behaviour |
|---|---|
| Neither `search` nor `source.csv` | Exit with an error message |
| `source.csv` path does not exist | Exit with `source.csv not found: <path>` |
| Both `source.csv` and `search` present | CSV mode wins; `search` is discarded silently |
| Unknown key in `search.filters` | Dropped, warned in the plan block, run continues |
| `has_phone: false` | Dropped, warned, run continues |
| `has_website: false` + `require_website: true` | Warned; see [Known discrepancies](#known-discrepancies) |
| Unknown key in `post_filters` | Ignored silently |
| Unknown top-level key | Ignored silently |
| Filter value of the wrong type or range | Not checked — passed through to the API |
| `relevance_filter` value not in the documented set | Not checked — passed through to the API |
| Enrich submissions ≠ lead count | `!! COUNT MISMATCH` in the log; `resume` the run |

---

## Two interactions worth knowing

**`has_website: false` forces `require_website: false`.** These two settings are exact opposites:
one searches for businesses without a website, the other discards leads that have no website.
Together they would delete the entire list *after* the scrape had already run. `load_job` detects
the contradiction, prints a `!` warning in the plan block, and overrides `require_website` to
`false` so the run does what you meant.

**`want_phone` is 10 credits** — five times an owner email, and the dominant term in the ceiling
of any job it is enabled for. It defaults to `false` for that reason. See
[credits.md](credits.md).
