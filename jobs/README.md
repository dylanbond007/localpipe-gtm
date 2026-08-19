# Jobs

Job specs live here. One JSON file per list you want to build.

`examples/` is tracked in git; everything else in this folder is gitignored, so your own specs
stay local.

## The examples

| File | What it demonstrates |
|---|---|
| [01-austin-plumbers.json](examples/01-austin-plumbers.json) | The starter. One city, 200 leads, owner email with business-email fallback. |
| [02-no-website-webdesign.json](examples/02-no-website-webdesign.json) | `has_website: false` — the web-design play. |
| [03-metro-sweep-multi-trade.json](examples/03-metro-sweep-multi-trade.json) | 5 trades × 9 suburbs = 45 pairs in **one** API request. |
| [04-enrich-existing-csv.json](examples/04-enrich-existing-csv.json) | CSV mode — no scrape, enrich a list you already have. |
| [05-decision-maker-title.json](examples/05-decision-maker-title.json) | Targeting a role instead of the owner, with phones on. |

## Using one

Always plan before you run — it shows the cost ceiling and never spends anything:

```bash
python3 engine/lp.py plan jobs/examples/01-austin-plumbers.json
python3 engine/lp.py run  jobs/examples/01-austin-plumbers.json --detach
python3 engine/lp.py status
```

Copy an example as a starting point rather than editing it in place:

```bash
cp jobs/examples/01-austin-plumbers.json jobs/my-list.json
```

Full field reference: [docs/reference/job-spec.md](../docs/reference/job-spec.md)
