# Contributing

## Reporting a problem

Open an issue with: what you ran, what you expected, what happened, and the relevant lines from
`runs/<run>/run.log`.

**Redact before posting.** Logs can contain business names and your run directory paths. Never
include your API key or a full results CSV.

## Development

No dependencies, no build step. The engine is Python 3.8+ standard library only, and it must
stay that way — a GTM operator should be able to clone this and run it without touching pip.

```bash
python3 engine/lp.py doctor          # verify your setup
python3 engine/lp.py plan jobs/examples/01-austin-plumbers.json
```

### Testing against a mock

Never iterate against the live API — it costs real credits. Point the engine at a local mock:

```bash
LOCALPIPE_API_BASE=http://127.0.0.1:8899/functions/v1 python3 engine/lp.py run jobs/x.json
```

Any server implementing `/maps-search`, `/get-scrape-results`, `/enrich` and `/get-job-results`
works. Test the paths that actually break in production: pagination past 5,000 results, 429
retry, a killed process mid-enrichment followed by `resume`, and a 401 mid-run.

### The rules the engine must never break

These come from LocalPipe's API documentation, and violating them silently loses user data:

1. Never loop cities or keywords — `query` and `location` are arrays.
2. Never add a timeout to a poll loop. Exit only on terminal status.
3. Always retry 429 — a 429 means the record was never accepted.
4. Always paginate until `has_more` is false.
5. Enrich submissions must equal lead count, and the engine must assert it.
6. 202 is success.
7. `"not found"` must never reach a CSV.

Any change that weakens one of these will be rejected regardless of what else it improves.

### Style

Match the surrounding code. Comments explain *why*, not *what*. If you add a field to the job
spec, document it in `docs/reference/job-spec.md` in the same PR.
