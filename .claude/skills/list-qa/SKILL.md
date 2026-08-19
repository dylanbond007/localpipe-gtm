---
name: list-qa
description: Inspect and quality-check a finished lead list before it goes anywhere near a sending tool or CRM. Use when someone asks how good a list is, whether it's ready to send, what the hit rate was, to summarize results, to check a CSV for problems, or to split a list into send-now versus verify-first segments.
argument-hint: [path to results.csv, or blank for the latest run]
allowed-tools: Bash, Read, SendUserFile
---

# QA a lead list

Target: **$ARGUMENTS** (blank → use the newest run under `runs/`)

## 1. Summarize it

```bash
python3 scripts/preview_csv.py runs/<run>/results.csv
```

This reports per-field coverage, the send-readiness split, email-provider mix, and a tripwire
for the literal string `"not found"` leaking into cells.

## 2. Read the numbers honestly

Judge against what the vertical can actually produce, not against 100%:

| Signal | What it means | What to do |
|---|---|---|
| High owner-name, low owner-email | Names are public, emails aren't discoverable | Enable `want_general_email` fallback; consider phones |
| Low both | Wrong category, or a vertical with thin web presence | Re-check `categories.py resolve`; widen filters |
| High business-email, low owner-email | Falling back constantly | Expected in trades; set expectations on reply rate |
| `enriched = no` on many rows | Run incomplete | `python3 engine/lp.py resume runs/<run>` |

For reference, a real production run — 200 Austin plumbers, websites required — returned 74%
owner names, 24% verified owner emails, 27% business emails, 51% any email. That is a normal,
healthy result for home services. Anyone promising 90% verified owner emails on local
businesses is selling something.

## 3. Segment before sending

Three distinct populations, three different treatments:

1. **Verified owner email** → send now, highest reply rate, personal address
2. **Business email only** → **verify first**. These are unverified on credit-based plans;
   sending to unverified `info@` addresses is the fastest way to burn a sending domain
3. **No email** → phone, LinkedIn, or drop

Never blend these into one campaign — the bounce rate from segment 2 will damage delivery for
segment 1.

## 4. Before it goes out

- Deduplicate against your CRM and suppression list
- Confirm CAN-SPAM basics: real identity, physical address, working opt-out
- If any contact is in the EU/UK, check the lawful basis — see @docs/explanation/compliance.md
- Warm the domain if it's new; ramp volume, don't blast

Related: @docs/explanation/compliance.md · @docs/how-to/troubleshooting.md
