# inbox/

Drop CSVs here that you want to enrich.

This folder is gitignored (except this file) because the lists you put here are your data —
and usually contain personal data.

```bash
cp ~/Downloads/my-apollo-export.csv inbox/leads.csv
```

Then point a job spec at it:

```json
{
  "name": "enrich-my-list",
  "source": { "csv": "./inbox/leads.csv" },
  "enrich": { "enabled": true, "want_email": true, "want_general_email": true,
              "general_email_fallback_only": true, "max_leads": 500 }
}
```

Any CSV with a business-name column works. Headers auto-map — `Business Name`, `Company`,
`Website`, `Address`, `Google Place ID` and snake_case equivalents are all recognized. Rows
without a business name are skipped and reported.

Copy files here rather than pointing at `~/Downloads` directly: paths with spaces and
parentheses cause trouble, and a run should be reproducible.

See [docs/how-to/enrich-existing-csv.md](../docs/how-to/enrich-existing-csv.md).
