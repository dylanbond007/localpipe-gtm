---
name: enrich-list
description: Add owner names, verified owner emails, business emails and direct phones to a list of businesses you already have. Use when someone has an existing CSV, spreadsheet or export they want contact data appended to — "enrich this CSV", "find owner emails for these companies", "I exported 5k businesses from Apollo, get me the owners", "add direct phones to this list", or when they drop a .csv file and ask for contacts. Handles files from a few rows up to tens of thousands.
argument-hint: [path to your CSV]
allowed-tools: Bash, Read, Write, Edit, Glob, SendUserFile
---

# Enrich an existing list

Target file: **$ARGUMENTS**

No scraping — this feeds rows straight into enrichment. Same protocol as @CLAUDE.md, minus the
search phase.

## 1. Look at the file before you spend anything

```bash
python3 - <<'PY'
import csv, sys
p = "<path>"
rows = list(csv.DictReader(open(p, newline='', encoding='utf-8-sig')))
print(f"rows: {len(rows)}")
print(f"columns: {list(rows[0].keys())}")
PY
```

You need a **business name** column at minimum. A website column materially improves hit rates;
without one the API falls back to a name + location Google lookup, which works but yields less.

Headers are auto-mapped — `Business Name`, `Company`, `Website`, `Address`, `Google Place ID`,
and snake_case equivalents all resolve. Rows with no business name are skipped and reported.

## 2. Write the spec

```jsonc
{
  "name": "enrich-<something-descriptive>",
  "source": { "csv": "./inbox/their-file.csv" },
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

Copy their file into `inbox/` (gitignored) rather than reading from Downloads — paths with
spaces and parentheses break things, and the run should be reproducible.

## 3. Plan — this is where cost becomes real

```bash
python3 engine/lp.py plan jobs/<slug>.json
```

Enrichment cost scales linearly with row count and there is no scrape to cap it. A 10,000-row
file with owner email on is **20,000 credits**. Turn phones on for the same file and it's 70,000.

**Always show the ceiling and get an explicit yes above 1,000 credits.** If the file is large,
offer a capped pilot first — `"max_leads": 500` — so they can measure hit rate on their actual
data before committing the full spend. Hit rates vary enormously by vertical.

## 4. Run it

```bash
python3 engine/lp.py run jobs/<slug>.json --detach
python3 engine/lp.py status
```

Submission runs at ~460/min, so a 10k file takes ~22 minutes just to submit, then enrichment
processes server-side. Poll until `[DONE]`. If they want to stop early:

```bash
python3 engine/lp.py cancel runs/<run>
```

Cancellation preserves everything already completed — nothing is wasted.

## 5. Deliver

```bash
python3 scripts/preview_csv.py runs/<run>/results.csv
```

The output CSV keeps every original column and appends the enrichment fields, so it merges back
into their CRM on the original key. Point out the send-readiness split and flag that
`business_email` is unverified.

Related: @docs/how-to/enrich-existing-csv.md · @docs/reference/job-spec.md
