# How to enrich a CSV you already have

You have a list. An Apollo export, a CRM dump, a purchased list, a `results.csv` from a previous
LocalPipe run. You don't need another Google Maps scrape — you need owner names, emails and
phones attached to the rows you already own.

That's CSV mode. You point a job spec at a file instead of a search, and the engine skips
straight to enrichment.

```jsonc
{ "name": "enrich-apollo-export", "source": { "csv": "./inbox/leads.csv" }, "enrich": { ... } }
```

Everything downstream is identical to a search run: same throttling, same 429 retries, same
resumability, same `results.csv`.

**Read this first if your file is large.** Search runs have a natural ceiling — the number of
businesses that actually exist in your cities. CSV mode has none. Cost scales linearly with row
count and nothing stops it. A 10,000-row file with owner email on is 20,000 credits. Turn phones
on and the same file is 130,000. The [pilot step](#5-run-a-capped-pilot-before-the-full-file) is
the whole safety mechanism.

---

## 1. Look at the file before you point anything at it

Two things matter: does it have a business-name column, and how many rows is it.

```bash
head -3 ~/Downloads/apollo-export.csv
wc -l  ~/Downloads/apollo-export.csv
```

If it's an `.xlsx`, export it to CSV first — the engine reads CSV only.

You don't need to do more inspection by hand than that. `plan` is the real inspector: it reads
the whole file, reports which columns it mapped, how many rows it had to skip, how many
duplicates it collapsed, and what the ceiling costs. Get the file into place first, then plan it.

---

## 2. Copy it into `inbox/`

```bash
mkdir -p inbox
cp ~/Downloads/apollo-export.csv inbox/leads.csv
```

Two reasons, and neither is aesthetic.

**`inbox/` is gitignored.** So is `*.csv` generally. Your lead list is often personal data;
keeping it inside `inbox/` means it stays on your machine and cannot be committed by accident.

**Short, stable, space-free paths don't break.** The path in `source.csv` is read directly by
Python, so a space in it is technically fine — but the same path gets typed into shell commands,
pasted into chat, and referenced days later when the run resumes. `~/Downloads/Q3 leads (final)
copy.csv` will eventually break one of those. `./inbox/leads.csv` never will. It also means the
file can't be moved or cleaned out of Downloads mid-run.

Use a descriptive filename — `inbox/apollo-hvac-tx.csv`, not `inbox/leads.csv` — once you have
more than one list in flight.

---

## 3. Which columns actually matter

The engine normalizes every header (lowercase, non-alphanumerics to underscores) and maps it onto
an internal field. Everything it does not recognize is ignored.

| Your header (any of these) | Maps to | What it does |
|---|---|---|
| `Business Name`, `Company`, `Company Name`, `Name` | `name` | **Required.** No name, no enrichment |
| `Website`, `Business Website`, `URL`, `Domain` | `website` | The single biggest driver of hit rate |
| `Address`, `Full Address`, `Street Address` | `full_address` | Disambiguates same-named businesses |
| `City` / `State` / `Zip`, `Postal Code` | `city` / `state` / `zip` | Used to synthesize a location if there's no address |
| `Google Place ID`, `Place ID` | `place_id` | Becomes the dedupe key and your join key later |
| `Phone`, `Phone Number` | `phone` | Carried through; also enables `post_filters.require_phone` |
| `Rating`, `Review Count`, `Reviews` | `rating`, `review_count` | Carried through |
| `Category`, `Business Type` | `matched_category` | Enables `post_filters.exclude_categories` |
| `Claimed`, `Is Claimed` | `is_claimed` | Enables `post_filters.is_claimed` |

snake_case versions of all of these work identically, which is why a previous run's `results.csv`
can be fed straight back in to re-enrich it.

Three consequences worth knowing before you're surprised by them:

- **Only the first column that maps to a given field wins.** A file with both `Company` and
  `Business Name` uses whichever appears first in the header row. If it picked the wrong one,
  delete or rename the loser before running.
- **A row with no business name is skipped entirely**, and `plan` tells you how many.
- **Columns the engine doesn't recognize are dropped from the output.** Your Apollo `Industry`,
  `Employee Count` and `LinkedIn URL` columns do not appear in `results.csv`. See
  [merging back](#8-merging-the-results-into-your-crm) — this is the part people get wrong.

---

## 4. Why website presence drives your hit rate

Enrichment starts from the business's web presence. When a row has a website, the engine passes it
as `business_website` and the lookup has a domain to work from — the site itself, the pages behind
it, and everything cross-referenced to that domain. When a row has no website, the only inputs are
the business name and a location string, and the search has to identify the business first before
it can find anyone at it.

Both paths work. `plan` reports the split explicitly:

```
  NO WEBSITE   2,140 (enriched via name + location lookup)
```

The no-website path is meaningfully weaker. This is exactly why the repo's one measured search run
— 200 Austin plumbers, `has_website: true` — got 74% owner names and 51% any-email: every row had
a domain. A purchased list that's half websiteless will not match that.

You have two options, and they're a real tradeoff:

- **`enrich.require_website: true`** — skip websiteless rows entirely. Cheaper, and the hit rate
  on what remains is higher. You lose those businesses.
- **Leave it false** — pay for the attempt on every row. Lower average yield, full coverage.

If you're not sure, run the pilot both ways on a few hundred rows and compare. It's the only way
to get a number that's true for *your* list.

---

## 5. Run a capped pilot before the full file

Nothing in CSV mode protects you from a large file. The plan block is a ceiling, and on a big
list that ceiling is genuinely reachable. So measure before you commit.

Write the job spec with a hard cap:

```jsonc
{
  "name": "apollo-hvac-pilot",
  "source": { "csv": "./inbox/apollo-hvac-tx.csv" },
  "dedupe": true,
  "enrich": {
    "enabled": true,
    "want_email": true,
    "want_phone": false,
    "want_general_email": true,
    "general_email_fallback_only": true,
    "require_website": false,
    "max_leads": 500
  }
}
```

`max_leads: 500` is a hard stop at submission time — the engine logs `! CAPPED at 500 of N leads`
and the remaining rows are never submitted, so they never cost anything.

**The cap takes the first 500 rows in file order, not a random sample.** If your export is sorted
by state, or alphabetically, or by the vendor's confidence score, your pilot measures one slice
and not the list. Shuffle first if that's a risk:

```bash
{ head -1 inbox/apollo-hvac-tx.csv; tail -n +2 inbox/apollo-hvac-tx.csv | sort -R; } \
  > inbox/apollo-hvac-tx-shuffled.csv
```

Plan it, run it, and read the result:

```bash
python3 engine/lp.py plan jobs/apollo-hvac-pilot.json
python3 engine/lp.py run  jobs/apollo-hvac-pilot.json --detach
python3 engine/lp.py status
python3 scripts/preview_csv.py runs/apollo-hvac-pilot-<stamp>/results.csv
```

Now you have a hit rate measured on your own data. Multiply it out. If 500 rows produced 90
verified owner emails, the full 10,000-row file will produce somewhere near 1,800 — and you can
decide whether 20,000 credits is worth 1,800 addresses *before* you spend it, instead of after.

---

## 6. Read the plan block

```bash
python3 engine/lp.py plan jobs/apollo-hvac.json
```

```
  JOB          apollo-hvac
  SOURCE       apollo-hvac-tx.csv
  ROWS         10,027 in file
               12 skipped (no business name)
  UNIQUE       9,884 after dedupe  (131 duplicate rows dropped)
  NO WEBSITE   2,140 (enriched via name + location lookup)
  MAPPED       city, full_address, name, phone, website
  THROTTLE     900/min -> ~11 min to submit all 9,884
  ENRICH       email, general_email | target: owner
  MAX CREDITS  29,652
               @ 3 credits/lead — ceiling, not a bill;
               credits are only charged when data is actually found.
```

*(Numbers above are illustrative shape, not a measured run — yours will differ.)*

Check four lines before you run anything.

**`MAPPED`** — if `name` isn't in that list, stop. Nothing will enrich.

**`ROWS` vs `UNIQUE`** — a large gap means the file is duplicated. Good: you just avoided paying
for the duplicates. A gap of zero on a file you know contains duplicates means the dedupe key
isn't discriminating; see [troubleshooting](#troubleshooting).

**`MAX CREDITS`** — the arithmetic is simply unique rows × credits per lead. Per-lead cost, as the
engine is configured:

| Field | Credits |
|---|---|
| `want_email` (owner email, verified) | 2 |
| `want_phone` (owner direct phone) | 10 |
| `want_general_email` (`business_email`, unverified) | 1 |

So the defaults are 3/lead, adding phones makes it 13/lead, and on 9,884 rows that's the
difference between 29,652 and 128,492. Credits are charged only when data is actually found, so
the real bill is lower — but the ceiling is what you should be budgeting against.

One honest caveat: the ceiling is computed from the unique row count and does **not** subtract
rows that `require_website` or `post_filters` will later discard. If you're using those, your true
ceiling is lower than the number printed.

**`THROTTLE`** — the engine holds itself to 900 submissions/minute. Ten thousand rows takes about
22 minutes just to submit, before any of them finish processing. Plan for the run to take a while.

---

## 7. Run it

```bash
python3 engine/lp.py run jobs/apollo-hvac.json --detach
```

Returns immediately; the run survives your shell closing. Poll it:

```bash
python3 engine/lp.py status
```

The phases you'll see are `ingest` → `enrich_submit` → `enrich_poll` → `done`. There's no scrape
phase and no fair-share scrape queue to wait on, which makes CSV runs more predictable than search
runs — the time is dominated by the submission throttle and the enrichment queue.

If it's interrupted — laptop sleeps, process killed, `!! COUNT MISMATCH` in the log:

```bash
python3 engine/lp.py resume runs/apollo-hvac-<stamp> --detach
```

Resume re-ingests nothing and re-submits nothing. It reads which keys already have a submission on
disk and sends only the gap. You cannot double-bill yourself by resuming.

### Cancelling mid-run

```bash
python3 engine/lp.py cancel runs/apollo-hvac-<stamp>
```

This is safe and it is the right move the moment a run looks wrong. It cancels every enrichment
job that hasn't reached a terminal state, stops the local runner process, and preserves everything
already collected. Jobs that already completed stay completed — you paid for those and you keep
them.

Then emit a CSV of what did finish:

```bash
python3 engine/lp.py csv runs/apollo-hvac-<stamp>
```

Cancellation is not instant across the whole fleet. Jobs already mid-processing come back as
`already_terminal`, not `cancelled`, and those are billable. The earlier you cancel, the more of
the run you save.

---

## 8. Merging the results into your CRM

**Read this before you plan the merge.** `results.csv` is a fixed schema. It is *not* your
original file with columns appended.

Every unique ingested row appears, in source-file order, with these 24 columns:

```
business_name, website, phone, full_address, city, rating, review_count,
matched_category, types, price_level, is_claimed, place_id, latitude, longitude,
owner_name, owner_first_name, owner_last_name, owner_email, owner_phone,
business_email, email_provider, owner_role, decision_maker_title, enriched
```

What survives from your file is the subset of columns the mapper recognized. What doesn't survive:
anything unmapped (`Industry`, `Employee Count`, `LinkedIn URL`, your own `Account ID`), and also
`state`, `zip` and `business_id` — those are read during ingest but not written to the output.

So the merge is a **join**, not a paste. Pick your key in this order:

1. **`place_id`** — if your source file carried a Google Place ID, it's in the output unchanged and
   it's a perfect key. This is the reason to include it if you have it.
2. **`business_name` + `full_address`** — the fallback, and the same pair the engine uses
   internally for dedupe. Reliable when addresses are present and consistently formatted.
3. **`business_name` alone** — only if your list is one row per business per market. Two "Joe's
   Plumbing" rows will collide.

The `enriched` column is `yes`/`no` — whether an enrichment record came back for that row at all.
Rows the pilot cap, `require_website`, or a `post_filter` excluded are present with `enriched: no`
and blank enrichment fields. That's your gap list if you want to come back for them later.

The API's literal negative result is the string `"not found"`. The engine converts it to a blank
cell, so nothing in `results.csv` should ever contain it. `preview_csv.py` checks this as a
tripwire before you import:

```bash
python3 scripts/preview_csv.py runs/apollo-hvac-<stamp>/results.csv
```

**Before you send to any of it:** `owner_email` is verified. `business_email` is not, on
credit-based plans — run it through a verification provider first or you will damage your sending
domain. See [../explanation/compliance.md](../explanation/compliance.md).

---

## Worked example: the 10,027-row bulk run

This repo ran a real bulk enrichment against a 10,027-row source CSV, in default configuration —
owner email on, business email as fallback, phones off, so 3 credits per lead at ceiling. It was
deliberately cancelled partway through to test the cancel path under load.

| | |
|---|---|
| Rows in source file | 10,027 |
| Enrichment submissions accepted before cancel | 4,613 |
| Sustained submission rate | ~450 requests/minute |
| Acceptance rate | 100% |
| 429s | zero |
| Cancel returned | 1,302 `cancelled` · 3,311 `already_terminal` |

Two things to take from that.

**The throttle holds.** 4,613 submissions at ~450/min with a 100% acceptance rate and not one 429
is the whole point of the engine's rate limiter. A 429 is not a retryable inconvenience — it means
the record was never accepted at all, with no job, no webhook, and no trace in your dashboard. An
integration that fires as fast as it can will silently lose a large fraction of a run this size.

**Cancel is real but not retroactive.** Of the 4,613 in flight, 1,302 were still cancellable;
3,311 had already reached a terminal state and were beyond recall. Those 3,311 are the ones that
could bill. At the ceiling rate, 4,613 submissions is 13,839 credits — but since credits are
charged only when data is actually found, and 1,302 never completed, the real charge was lower.
We don't have the exact billed figure, so treat the ceiling as the number you'd have had to be
willing to spend, not the number that was spent.

A genuine API bug surfaced here and is worth knowing about: `POST /cancel-enrich-job` returns
HTTP 500 when given 500 job IDs — the documented maximum — but succeeds instantly with 100. The
engine cancels in batches of 100 for this reason. If you're building your own integration against
this endpoint, don't use the documented batch size.

---

## Troubleshooting

**`MAPPED` doesn't include `name`, or every row is skipped.**
The engine found no column it recognizes as a business name. Rename your column to
`Business Name` and re-plan. If you have a column that *is* the name under an unusual header
(`Account`, `Practice`, `Legal Entity`), renaming the header is the fix — the alias list is fixed
and doesn't learn.

**`UnicodeDecodeError` when planning.**
The file isn't UTF-8. Excel on Windows commonly writes CP-1252. A UTF-8 BOM is handled
automatically; a genuine CP-1252 file is not. Convert it:

```bash
iconv -f WINDOWS-1252 -t UTF-8 inbox/leads.csv > inbox/leads-utf8.csv
```

**`<path>: no header row`.**
The first line of the file is blank or the file is empty. Some exporters prepend a title row —
delete everything above the real header.

**Duplicates aren't being collapsed.**
The dedupe key is `place_id` when present, otherwise `business_name|full_address`, both
lowercased. If your file has no address and no city/state columns, the key degrades to the name
alone with an empty address — which over-collapses (two genuinely different "Elite Auto Repair"
rows in different cities become one). Add a city column and re-plan; the engine synthesizes a
location from city and state when there's no address.

**Too many duplicates are being collapsed and you're losing rows.**
Same cause, opposite symptom. Check the `UNIQUE` line against what you expect. If it's dropping
legitimate rows, the fix is more location data in the file, not `dedupe: false` — turning dedupe
off means paying twice for genuinely identical rows.

**The file is enormous.**
Above roughly 20,000 rows, expect the submission phase alone to take 25+ minutes at 900/min, and
budget accordingly. Nothing breaks, but split the file if you want partial results sooner — each
run produces its own independent `results.csv`, and you can concatenate them. Always pilot first
at this size.

**The list is full of franchises or chains you don't want.**
`post_filters` work in CSV mode exactly as they do in search mode, and they run *before*
submission, so excluded rows cost nothing:

```jsonc
"post_filters": {
  "exclude_name_contains": ["Roto-Rooter", "Mr. Rooter", "Benjamin Franklin"],
  "require_phone": true
}
```

**Hit rate came back much lower than the repo's measured 200-plumber run.**
Check the `NO WEBSITE` line in the plan block first — that's usually the whole explanation. A
purchased list with thin web presence will not match a Maps scrape filtered on `has_website: true`.
Rates also vary a lot by vertical: LocalPipe reports 75% owner name and 60% combined email
platform-wide, but home services skew toward business emails while professional services skew
toward owner emails.

**`!! COUNT MISMATCH` in the log.**
Submissions didn't equal the lead count. Do not treat the run as complete. Run
`resume runs/<run> --detach` — it submits only the gap and re-submits nothing.

**`401` or `402` and the run aborts immediately.**
Bad key or no credits. The engine deliberately aborts the whole fleet on the first one rather than
grinding through the remaining thousands of doomed calls. Run `python3 engine/lp.py doctor`, fix
the cause, then `resume`. Nothing was queued, so nothing was spent.

---

## Related

- [Reference: job spec](../reference/job-spec.md) — every field, both modes
- [Reference: credits](../reference/credits.md) — per-field costs
- [Reference: CLI](../reference/cli.md) — every command
- [How-to: control costs](control-costs.md) — caps, pilots, and the credit gate
- [How-to: troubleshooting](troubleshooting.md) — errors across both modes
- [Explanation: compliance and deliverability](../explanation/compliance.md) — read before you send
- Starter spec: [`jobs/examples/04-enrich-existing-csv.json`](../../jobs/examples/04-enrich-existing-csv.json)
