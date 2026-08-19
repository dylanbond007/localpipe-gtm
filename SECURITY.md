# Security

## Reporting a vulnerability

Email **dylan@localpipe.io**. Please do not open a public issue for security reports.

## Your API key

Your key lives in `.env`, which is gitignored and written with `chmod 600` by
`scripts/setup.sh`. A few rules:

- **Never commit `.env`.** If you think you have, rotate the key immediately at
  [app.localpipe.io](https://app.localpipe.io/) and then clean your history.
- **Never paste your key into a GitHub issue**, a screenshot, or a support thread.
- `.claude/settings.json` denies Claude read access to `.env`, so the agent can use your key
  through the engine without ever seeing its value.
- Keys can be rotated at any time. `python3 engine/lp.py doctor` verifies a key without
  spending credits.

## The Supabase anon key

`engine/lp.py` contains a Supabase anonymous key used for the two polling endpoints
(`get-job-results`, `get-scrape-results`). This is published in LocalPipe's own public API
documentation and is designed to be public — anon keys carry no user privileges. It is not a
secret and does not identify you. Your `lp_` key is the credential that matters.

## The data you collect

Runs produce personal data: owner names, personal email addresses, and direct phone numbers.

- `runs/` is gitignored. Keep it that way.
- Treat exported CSVs as personal data under GDPR, UK GDPR, CCPA and equivalents — that means
  retention limits, deletion on request, and not emailing them around casually.
- Read [docs/explanation/compliance.md](docs/explanation/compliance.md) before you send anything.
