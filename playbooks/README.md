# Playbooks

Six vertical plays, each with a complete job spec, worked cost arithmetic, and the outreach
angle. Pick one, plan it, run it.

Every playbook follows the same structure: **the signal** (what the filter finds and why it
predicts a buyer), **the job spec**, **the ceiling** (worked credit arithmetic), **running it**,
**what to expect**, **the outreach angle**, and **watch out for**.

| Play | The filter | Who runs it |
|---|---|---|
| [No website](no-website-rebuild.md) | `has_website: false` | Web design, site rebuilds |
| [Reputation rescue](reputation-management.md) | `max_rating: 3.5`, `min_reviews: 5` | Reputation management, review services |
| [Unclaimed listings](unclaimed-listings.md) | `post_filters.is_claimed: false` | Local SEO, GBP optimization |
| [Territory mapping](territory-mapping.md) | Find-ALL, enrichment off | Field sales, RevOps, TAM sizing |
| [Commercial services B2B](commercial-services-b2b.md) | `decision_maker_title` | Janitorial, HVAC maintenance, facilities |
| [Home-services roll-up](home-services-rollup.md) | `min_reviews` + phones | Search funds, PE, franchise development |

## Channel economics

Which contact field you pay for should follow your first-sale value, not your enthusiasm.

| Field | Credits | Justified when |
|---|---|---|
| `want_general_email` | 1 | Always — cheap fallback coverage |
| `want_email` (owner) | 2 | Almost always. The default. |
| `want_phone` (direct) | 10 | First-sale value clears roughly $2,000 |

**Email-first plays** — reputation management, unclaimed listings — sell recurring services with
a first sale under $500. Ten-credit phones on a metro-wide sweep cost more than the deal.

**Phone-first plays** — roll-up origination, franchise conversion, and no-website prospecting
(where email is structurally hard to find because there's no domain to key off) — have ticket
sizes that make the credit cost irrelevant.

## The two-phase pattern

Scraping is free. Enrichment is not. The cheapest way to work an unfamiliar market:

1. **Census it for nothing.** Find-ALL scrape with `"enrich": { "enabled": false }`. You get
   every business, with ratings, review counts, websites and coordinates, for zero credits.
2. **Enrich only what's worth it.** Filter that CSV down to the segment you actually want, then
   run it back through as a `source.csv` job.

[Territory mapping](territory-mapping.md) is the worked example.

## Before you run any of these

Several plays here exceed 1,000 credits at metro scale, which means the engine will ask for
explicit approval. Read the ceiling arithmetic in the playbook before you say yes. `limit` is a
total cap per `/maps-search` task, so the multiplier that matters is the keyword count: with an
integer limit the engine sends one request per keyword, and the ceiling is `requests × limit`.

And read [compliance](../docs/explanation/compliance.md) before any of this reaches a sending
tool. The plays that target owner mobiles carry materially more legal risk than the ones that
target `info@`.
