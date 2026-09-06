# Home-services roll-up origination

This play is run by search funds, independent sponsors, family offices and lower-middle-market
private equity firms building proprietary deal flow in the trades — HVAC, plumbing, electrical,
roofing, pest control. What they sell is a liquidity event: a cash offer for a business the
owner spent twenty years building. There is exactly one channel that works for that pitch, and
it is the owner's direct mobile number. You cannot buy a company by emailing `info@`. That makes
this the one play in this folder where `want_phone: true` is not a judgement call — it is the
entire product, and the 10 credits it costs are irrelevant against a ticket size measured in
millions.

Read the honesty section before you spend anything. This play has the worst documented conversion
rate of any play in this repo, and the numbers below are not ours.

## The signal

A Google Maps scrape cannot tell you what a business earns. It returns no revenue, no headcount,
no EBITDA, no ownership structure, no fleet size, no customer concentration. The only size proxy
available is `review_count`, and it is genuinely lossy: a residential HVAC company that has asked
every customer for a review for eight years will out-review a commercial mechanical contractor
doing five times the revenue on a handful of institutional accounts. A high review count also
correlates with consumer-heavy, low-ticket work, which is often the *less* attractive half of a
trade.

So be precise about what this list is. It is a top-of-funnel screen, not a qualified target list.
The screen says: this is a claimed, independently branded, established-looking operator in a
consolidating trade, in a metro we want, with an owner-adjacent phone number attached. Whether it
clears the target band — the lower-middle-market origination range typically cited by M&A advisors
is $500K to $25M EBITDA — is established on the call, not in the CSV.

The filters that carry real signal:

| Filter | What it screens for | Honest limitation |
|---|---|---|
| `min_reviews: 40` | Operating history and consumer volume | Correlates with residential mix, not revenue |
| `min_rating: 3.5` | Not a distressed or fly-by-night operation | Deliberately loose; a 3.6 with 400 reviews is a real business |
| `has_website: true` | Has invested in the business as an asset | Excludes some very good one-truck-to-ten-truck shops |
| `has_phone: true` | Reachable at all | Free, server-side. Never pass `has_phone: false` — it excludes every listing that *has* a phone |
| `post_filters.is_claimed: true` | An owner is actively managing the profile | Client-side only; `filters.is_claimed` silently does nothing |
| `post_filters.exclude_name_contains` | Drops franchise and already-consolidated brands | Name matching is blunt; a franchisee trading under a local name slips through |

The franchise exclusion matters more than it looks. A Roto-Rooter or Aire Serv location is
already inside somebody's platform, and an Orkin branch is not for sale. Every one of those you
drop before enrichment is 12 credits you do not spend. The engine applies `post_filters` after
the scrape and before enrichment for exactly this reason.

## The job spec

Five trades across twelve Southeast metros. Change the geography to your thesis; the shape holds.

```json
{
  "name": "southeast-hvac-rollup-targets",
  "search": {
    "queries": [
      "hvac contractor",
      "plumber",
      "electrician",
      "roofer",
      "pest control service"
    ],
    "locations": [
      "Charlotte, NC", "Raleigh, NC", "Greensboro, NC", "Winston-Salem, NC", "Durham, NC",
      "Charleston, SC", "Columbia, SC", "Greenville, SC",
      "Nashville, TN", "Knoxville, TN", "Chattanooga, TN", "Memphis, TN"
    ],
    "limit": 100,
    "filters": {
      "min_reviews": 40,
      "min_rating": 3.5,
      "has_website": true,
      "has_phone": true
    },
    "relevance_filter": "off",
    "resolve_categories": true
  },
  "post_filters": {
    "is_claimed": true,
    "exclude_name_contains": [
      "roto-rooter", "mr. rooter", "benjamin franklin", "one hour", "aire serv",
      "rescue rooter", "terminix", "orkin", "mosquito joe", "servicemaster",
      "ars/", "home depot", "lowe's"
    ]
  },
  "dedupe": true,
  "enrich": {
    "enabled": true,
    "want_email": true,
    "want_phone": true,
    "want_general_email": false,
    "general_email_fallback_only": false,
    "decision_maker_title": null,
    "require_website": true,
    "max_leads": 500
  }
}
```

Two deliberate choices worth defending. `want_general_email` is `false`: an unverified `info@`
address is worth something in a marketing play and worth nothing here, because the whole premise
is reaching the owner rather than the front desk. And `decision_maker_title` stays `null`, which
targets the owner — in a $2M-EBITDA plumbing company the owner *is* the decision maker, and
naming a title like "General Manager" would route you to an employee who cannot sell you anything.

All five queries in this spec are already exact Google category names, so `plan` resolves them at
full confidence with no `! low confidence` warnings. If you swap in a broader term, read the plan
block before running.

## The ceiling

The arithmetic, exactly as the engine computes it:

| Step | Value |
|---|---|
| Keywords | 5 |
| Locations | 12 |
| Keyword × location pairs | 60 |
| `/maps-search` requests (one per keyword, integer limit) | **5** |
| `limit` per request (total cap, shared across its 12 cities) | 100 |
| Max leads scraped | 5 × 100 = 500 |
| `enrich.max_leads` cap | 500 (matches — not binding here) |
| Billable leads | 500 |

Per-lead credit build-up, using the engine's configured ceiling values:

| Line item | Credits |
|---|---|
| Owner direct phone (`want_phone`) | 10 |
| Owner email (`want_email`) | 2 |
| Business email (`want_general_email`, off here) | 0 |
| **Per lead** | **12** |

**500 leads × 12 credits = 6,000 credits maximum.** If you drop `want_email` and buy phones only,
it is 500 × 10 = 5,000. Either way this is six times the 1,000-credit auto-launch threshold, so
**this play always requires an explicit yes before launch.** Show the operator the ceiling and
wait.

Three things keep the real bill below the ceiling. Credits are charged only when data is actually
found, so every miss is free. The `post_filters` run before enrichment, so franchises and
unclaimed listings are discarded at zero cost. And `require_website: true` drops no-site leads
before submission. The 60 pairs also collapse into a single `/maps-search` request — 5 keywords
fits the 5-per-request maximum and 12 locations fits the 25-per-request maximum — so the scrape
itself is one call and free on all plans.

**Pilot first.** Set `enrich.max_leads` to `80` and the ceiling drops to 960 credits, just under
the approval threshold. That buys you a real phone hit rate on your own geography and your own
trades before you commit 6,000. Do this. Nobody in this repo has measured owner-phone yield in
production, and your first honest number is worth more than any estimate below.

## Running it

```bash
python3 engine/lp.py plan jobs/southeast-hvac-rollup-targets.json
```

Read the plan block. Confirm `MAX CREDITS 6,000`, confirm no `! low confidence` category
warnings, confirm the `POST-FILTERS` line lists both `is_claimed` and your exclusion list. Get the
approval. Then launch detached and poll:

```bash
eval "$(grep -h '^export LOCALPIPE_API_KEY=' ~/.zshrc | tail -1)" && \
  python3 engine/lp.py run jobs/southeast-hvac-rollup-targets.json --detach

python3 engine/lp.py status
```

Keep calling `status` roughly every 30–60 seconds until the phase line reads `[DONE]` or
`[FAILED]`. Do not stop early. When it finishes:

```bash
python3 scripts/preview_csv.py runs/<run>/results.csv
```

If anything interrupts the run, resume it — the engine re-submits nothing and never double-bills:

```bash
python3 engine/lp.py resume runs/<run> --detach
```

To stop an in-flight run while keeping everything already collected:

```bash
python3 engine/lp.py cancel runs/<run>
```

The columns that matter in `results.csv` are `owner_name`, `owner_first_name`, `owner_phone`,
`owner_email`, and `review_count`. Sort by `owner_phone` descending and work that block first.

## What to expect

Start from the one production run this repo has actually measured. 200 Austin plumbers with
`has_website: true`, a single real run: 200 leads, 148 owner names (74%), 48 verified owner
emails (24%), 54 business emails (27%), 102 leads with some email (51%). Total runtime about 27
minutes, of which roughly 14 minutes was the Maps scrape. That run had `want_phone` off, so **it
tells you nothing about phone yield.**

For phones we have no measured figure at all. LocalPipe publishes a platform-wide rate of 20%
owner phone (alongside 75% owner name, 60% combined email, sub-1% bounce) — that is a vendor
claim about the platform, not something observed in this repo, and you should treat it as a
hypothesis to test with the 80-lead pilot rather than a number to plan against.

If the published 20% held, a 500-lead run would yield about 100 owners you can actually dial,
and the phone spend would land near 500 × 0.20 × 10 = 1,000 credits rather than the 5,000
ceiling, because misses are free. Do not put that in a memo until your pilot confirms it.

What varies most: trade and metro. Owner-operator trades with heavy local branding tend to expose
more owner identity than franchise-dense ones, and a market saturated with private-equity-owned
platforms will return more already-consolidated names that your exclusion list has to catch. This
directional claim is reasoning from the sourcing model — Google Maps, business websites, Facebook,
Instagram, BBB and Secretary of State filings — not from a measurement we have run.

## The outreach angle

Lead with the hard numbers, because they set expectations correctly and they are the reason this
play needs the phone.

M&A advisory firms publish the following, and it is worth saying plainly that those firms sell
intermediated deal flow and therefore have a commercial interest in making DIY outbound look
expensive:

- Direct owner outreach converts at **under 1%**, over extended timeframes measured in quarters
  and years, not weeks.
- Inbound from advisors converts at **5–15%**, because the seller arrives pre-qualified and has
  already decided to transact.
- Sophisticated operators in HVAC and pest control already receive **5–10 cold M&A approaches per
  quarter**. Your message is not novel. It is the fourth one this month.
- Partner-led outreach converts **5–10x better** than associate-led outreach.
- A dedicated BDR costs **$180K–$250K per year** and produces **2–4 closed deals**.
- Proprietary deals price **0.5–1.5 turns better** than broker-listed processes.

Read those together and the strategy falls out. The 5–10x partner-versus-associate gap is the
single most actionable finding on the list, and it says the **sender's identity matters more than
the list does**. A perfectly built 500-name target list worked by an analyst underperforms a
mediocre list worked by the partner who will sign the LOI. If the person making the calls cannot
credibly say "I am the one who buys the company," this play does not work regardless of data
quality. Build the list; do not delegate the dialing.

The under-1% figure and the 0.5–1.5 turn pricing advantage are the same trade-off from two sides.
You accept a brutal response rate to avoid a banker-run auction. At 500 targets and a 1%
conversion, this list is a handful of live conversations — which, against a lower-middle-market
ticket, is a defensible use of 6,000 credits and a partner's calendar.

Practically, given the 5–10 approaches per quarter that these owners already field, the opening
30 seconds have to do something the other nine did not. Naming the specific business, its actual
tenure and its market — details you have from the scrape — separates you from the generic sweep.
State that you are a buyer rather than a broker, that there is no listing and no auction, and
that you are calling because of what the business is, not because it appeared on a list. That
last claim has to be true, which is the real argument for a tight thesis-driven geography over a
national sweep.

We have not A/B tested any of this. It is reasoning from the published conversion figures, not a
measured result.

## Watch out for

**`want_phone` is 10 credits, and the engine bills the ceiling in the plan block, not the
outcome.** A `"limit": "all"` sweep with phones on across 25 metros is a five-figure ask.
Always cap with `enrich.max_leads`. The engine logs loudly when it truncates, and that log line
is your receipt.

**`filters.is_claimed` silently does nothing.** It is not in the server-side `VALID_FILTERS` set.
The engine now warns you and points at `post_filters.is_claimed`, but if you are copying a spec
from elsewhere, check the plan block for a `!` warning line rather than assuming.

**`limit` is per keyword × location pair.** This spec's `100` is 6,000 potential leads, not 100.
Getting this wrong on a 10-credit-per-lead play is the most expensive mistake available here.

**Do not treat `review_count` as a revenue proxy in a memo.** It is a rough activity signal. Any
size, revenue or EBITDA figure attached to a row in this CSV came from somewhere other than
LocalPipe, and should be labelled as such.

**Franchise name matching is incomplete by construction.** Franchisees frequently trade under a
local name with the brand appearing nowhere in the Google listing. Expect some already-owned
businesses to survive the filter and get caught on the call instead.

**`business_email` is unverified.** This spec turns it off, and it should stay off here. If you
enable it for a different segment, do not put an unverified address into a sequence that claims
to be a personalized approach from a buyer.

**Owner contact data is regulated data.** Direct-dial mobile outreach for M&A sits under different
rules than B2B marketing email in several jurisdictions, and a personal mobile is personal data.
See [../docs/explanation/compliance.md](../docs/explanation/compliance.md) before you load 500
mobile numbers into a dialer.

**A run that ends in `!! COUNT MISMATCH` is not complete.** Run `resume` and let it close the gap
before you report the list as delivered.

Related: [../docs/reference/job-spec.md](../docs/reference/job-spec.md) ·
[../docs/how-to/control-costs.md](../docs/how-to/control-costs.md) ·
[../docs/reference/credits.md](../docs/reference/credits.md) ·
[../docs/how-to/troubleshooting.md](../docs/how-to/troubleshooting.md)
