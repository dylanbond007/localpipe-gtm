# Territory and TAM mapping

This play is for whoever owns coverage decisions on a field sales team — a VP of Sales carving
regions for reps, a founder deciding which three metros to hire into next, a RevOps analyst who
has been asked how big the market actually is and does not want to answer with a guess. It sells
anything that requires a human to show up or know the local market: payments hardware, POS
systems, commercial insurance, equipment finance, franchise development, uniform and linen
service, food distribution. The play runs in two phases, and the first phase costs nothing.

## The signal

The signal here is not a filter. It is the absence of one.

Google Maps scraping is free on every LocalPipe plan. Credits are consumed only by enrichment —
finding the owner's name, email, or direct phone. So a Find-ALL scrape with `enrich.enabled: false`
returns a complete census of every business matching your categories in every market you name, at
zero credit cost, with the fields you need to reason about territory:

| Field | What it tells you |
|---|---|
| `city`, `full_address` | Which market the business actually sits in |
| `latitude`, `longitude` | Density — where the clusters are inside a metro |
| `review_count` | A rough, badly-behaved size proxy (see the warning below) |
| `rating` | Quality distribution across a market |
| `is_claimed` | Whether the owner has ever touched their Google listing |
| `website`, `phone` | Whether a lead is reachable at all before you pay to enrich it |
| `matched_category` | Which of your keywords the business landed under |

Phase two spends credits only on the slice you decided is worth paying for. The census tells you
that Fort Worth has 380 qualifying roofers and Boerne has 22; you enrich Fort Worth and you do not
hire a rep for Boerne. Every credit you would have spent enriching the businesses you were never
going to call is a credit you never spent.

**On `review_count` as a size proxy.** It is a weak one and you should treat it as such. Review
count tracks two things: consumer transaction volume, and how disciplined the business is about
asking for reviews. It does not track revenue. A commercial HVAC contractor doing eight figures on
property-management contracts may have 11 reviews, because facilities managers do not review their
vendors on Google. A three-truck residential plumber with an automated review-request text may have
900. So `review_count` systematically understates exactly the B2B-heavy operators that most field
sales teams want most. Use it to separate "has any commercial trace at all" from "is a one-person
side business," and stop there. If you need real size signal, the census gives you names and
addresses — pair it with a data source that actually measures revenue.

Standard sales-operations guidance on territory design weighs four inputs: total market potential,
the count of existing accounts, the number of promising leads, and the length of the sales cycle.
The same guidance holds that geographic segmentation is the right cut specifically when reps need
local market knowledge or when field travel is a real cost — which describes local-business field
sales exactly. That is documented practice, not a LocalPipe measurement. This play produces the
first and third of those four inputs; your CRM has the second, and only you know the fourth.

## The job spec

### Phase 1 — the free census

Save this as `jobs/tx-triangle-census.json`. Note `enrich.enabled: false`. That single field is
what makes the run free.

```json
{
  "name": "tx-triangle-census",
  "_comment": "Phase 1: free Find-ALL census. Scraping costs zero credits. No enrichment.",
  "search": {
    "queries": [
      "plumber",
      "hvac contractor",
      "electrician",
      "roofer",
      "landscaper",
      "general contractor"
    ],
    "locations": [
      "Dallas, TX", "Fort Worth, TX", "Arlington, TX", "Plano, TX", "Irving, TX",
      "Garland, TX", "Frisco, TX", "McKinney, TX", "Denton, TX", "Mesquite, TX",
      "Houston, TX", "Pasadena, TX", "Sugar Land, TX", "The Woodlands, TX", "Katy, TX",
      "Pearland, TX", "Baytown, TX", "Conroe, TX",
      "San Antonio, TX", "New Braunfels, TX", "Schertz, TX", "Boerne, TX",
      "Austin, TX", "Round Rock, TX", "Cedar Park, TX", "Georgetown, TX",
      "San Marcos, TX", "Pflugerville, TX", "Kyle, TX", "Leander, TX"
    ],
    "limit": "all",
    "filters": {},
    "relevance_filter": "off",
    "resolve_categories": true
  },
  "dedupe": true,
  "enrich": {
    "enabled": false
  }
}
```

`filters` is deliberately empty. Server-side filters are free and they do save you credits later,
but in phase 1 they delete rows from the census, and a census with `min_rating: 4.0` applied cannot
answer "how many roofers are in this metro." Filter in phase 2, where filtering is what saves money.

### Phase 2 — enrich one territory

After you have analysed the census and sliced out the rows you want (commands below), point a CSV
job at the slice. Save as `jobs/territory-north-dfw.json`.

```json
{
  "name": "territory-north-dfw",
  "_comment": "Phase 2: enrich only the slice phase 1 justified. 3 credits/lead ceiling.",
  "source": { "csv": "./inbox/territory-north-dfw.csv" },
  "dedupe": true,
  "enrich": {
    "enabled": true,
    "want_email": true,
    "want_phone": false,
    "want_general_email": true,
    "general_email_fallback_only": true,
    "require_website": false,
    "max_leads": 300
  }
}
```

The engine auto-maps a `results.csv` from phase 1 straight back in: `business_name`, `website`,
`full_address`, `city`, `phone`, `rating`, `review_count`, `place_id`, `latitude`, `longitude`
and the rest all map to internal fields on ingest. Because `place_id` survives the round trip, the
dedupe key is stable across both phases — the same business will not be enriched twice.

## The ceiling

**Phase 1 arithmetic.** Six keywords and thirty locations is 180 keyword × location pairs. The API
caps a single request at 5 keywords and 25 locations, so the engine chunks 6 keywords into 2 groups
and 30 locations into 2 groups, and issues 2 × 2 = **4 requests** — not 180. `limit: "all"` means
Find ALL mode, so lead volume is genuinely unbounded and the plan says so.

```
  BATCHING     180 keyword x location pairs -> 4 /maps-search request(s)
  LIMIT        all per pair  (Find ALL mode — no cap)
  MAX LEADS    unbounded
  ENRICH       disabled (scrape only)
```

There is no `MAX CREDITS` line because there is nothing to charge. Google Maps scraping is free on
all plans, and with `enrich.enabled: false` the engine skips the enrichment phases entirely and goes
straight to writing `results.csv`. **Phase 1 costs 0 credits regardless of how many leads it
returns.** An unbounded lead count on a free scrape is not a risk; it is the point. This is the only
job in the folder you can launch without doing cost arithmetic first.

**Phase 2 arithmetic.** Credits per lead are set by which enrichment fields you turn on:

| Field | Credits | On in this spec |
|---|---|---|
| `want_email` (verified owner email) | 2 | yes |
| `want_general_email` (business email, unverified) | 1 | yes |
| `want_phone` (owner direct phone) | 10 | no |
| **Total per lead** | **3** | |

Those are the engine's configured ceiling values. LocalPipe's own published sources disagree with
each other on the per-field cost, so the engine deliberately uses the highest figure from any
official source — see [../docs/reference/credits.md](../docs/reference/credits.md). Credits are
charged only when data is actually found, so the plan block's number is a ceiling, not a bill.

Worked from a real slice. Filtering a phase-1 census down to one city with `review_count >= 10`
produced 2,384 rows in a test run:

| Phase 2 scope | Leads | × 3 credits | Approval? |
|---|---|---|---|
| Whole territory, uncapped | 2,384 | 7,152 | Yes — well over 1,000 |
| `max_leads: 500` | 500 | 1,500 | Yes — over 1,000 |
| `max_leads: 300` (the spec above) | 300 | 900 | No — under the line, just launch it |
| Add `want_phone: true` to the 300 | 300 | 3,900 | Yes — phones are 10 credits each |

**Anything above 1,000 MAX CREDITS needs an explicit yes before you launch it.** Run `plan` and read
the number out loud before spending someone else's money. Full cost mechanics live in
[../docs/how-to/control-costs.md](../docs/how-to/control-costs.md).

## Running it

Launch the census. It is free, so there is nothing to approve.

```bash
python3 engine/lp.py plan jobs/tx-triangle-census.json
python3 engine/lp.py run  jobs/tx-triangle-census.json --detach
```

Poll until you see `[DONE]`. A 180-pair Find-ALL sweep is a long scrape; keep checking every 30–60
seconds and do not end the turn early.

```bash
python3 engine/lp.py status
```

Set `RUN` to the run directory the launch printed, then run the three analyses.

```bash
RUN=runs/tx-triangle-census-20260819-101500
```

**Counts by city — market size, the first territory-design input.**

```bash
python3 - "$RUN/results.csv" <<'PY'
import csv, sys, collections
rows = list(csv.DictReader(open(sys.argv[1], encoding="utf-8-sig")))
by_city = collections.Counter((r.get("city") or "(blank)") for r in rows)
for city, n in by_city.most_common():
    print(f"{n:7,}  {city}")
print(f"{len(rows):7,}  TOTAL across {len(by_city)} cities")
PY
```

**Density — where the clusters are inside a metro, which is what actually sets a rep's drive time.**
Coordinates are rounded to two decimals, roughly a 1.1 km square. Each line comes with a Maps link
so you can look at the block.

```bash
python3 - "$RUN/results.csv" <<'PY'
import csv, sys, collections
rows = list(csv.DictReader(open(sys.argv[1], encoding="utf-8-sig")))
cells, missing = collections.Counter(), 0
for r in rows:
    try:
        lat, lon = float(r["latitude"]), float(r["longitude"])
    except (TypeError, ValueError, KeyError):
        missing += 1
        continue
    cells[(round(lat, 2), round(lon, 2))] += 1
for (lat, lon), n in cells.most_common(15):
    print(f"{n:6,}  {lat:8.2f},{lon:9.2f}   https://www.google.com/maps/@{lat},{lon},14z")
print(f"\n{len(cells):,} occupied cells (~1.1 km square each); {missing:,} rows had no coordinates")
PY
```

**Review-count distribution — the rough size proxy, with all the caveats above still applying.**

```bash
python3 - "$RUN/results.csv" <<'PY'
import csv, sys, collections, statistics
rows = list(csv.DictReader(open(sys.argv[1], encoding="utf-8-sig")))
def rc(r):
    try:
        return int(float(r.get("review_count") or 0))
    except ValueError:
        return 0
BUCKETS = [(0, 0, "0 (no reviews)"), (1, 9, "1-9"), (10, 49, "10-49"),
           (50, 199, "50-199"), (200, 10**9, "200+")]
counts = collections.Counter()
for r in rows:
    n = rc(r)
    for lo, hi, label in BUCKETS:
        if lo <= n <= hi:
            counts[label] += 1
            break
for _, _, label in BUCKETS:
    share = 100.0 * counts[label] / len(rows) if rows else 0
    print(f"{label:>14}  {counts[label]:7,}  {share:5.1f}%")
vals = sorted(rc(r) for r in rows)
if vals:
    print(f"\nmedian {statistics.median(vals):.0f}   "
          f"p90 {vals[int(len(vals) * 0.9) - 1]:,}   max {vals[-1]:,}")
PY
```

**Slice the territory you decided to pay for.** Take the city strings from the counts table above —
use them exactly as they appear there, not as you typed them in `locations`, because the `city`
field comes from the business's own address.

```bash
python3 - "$RUN/results.csv" ./inbox/territory-north-dfw.csv <<'PY'
import csv, sys

SRC, DST = sys.argv[1], sys.argv[2]
CITIES = {"Plano", "Frisco", "McKinney", "Denton"}   # exact strings from the counts table
MIN_REVIEWS = 10                                     # drop the long tail you won't call

def rc(r):
    try:
        return int(float(r.get("review_count") or 0))
    except ValueError:
        return 0

with open(SRC, newline="", encoding="utf-8-sig") as fin:
    reader = csv.DictReader(fin)
    kept = [r for r in reader
            if (r.get("city") or "").strip() in CITIES and rc(r) >= MIN_REVIEWS]
    kept.sort(key=rc, reverse=True)    # so max_leads truncates the tail, not the top
    with open(DST, "w", newline="", encoding="utf-8") as fout:
        writer = csv.DictWriter(fout, fieldnames=reader.fieldnames)
        writer.writeheader()
        writer.writerows(kept)
print(f"{len(kept):,} rows -> {DST}")
PY
```

Then plan phase 2, read the ceiling, and launch only if it is under 1,000 or you have a yes.

```bash
python3 engine/lp.py plan jobs/territory-north-dfw.json
python3 engine/lp.py run  jobs/territory-north-dfw.json --detach
python3 engine/lp.py status
python3 scripts/preview_csv.py runs/<run>/results.csv
```

Repeat the slice-and-enrich step per territory as reps come online. The census is a fixed asset; you
paid nothing for it and you can cut it a dozen different ways without going back to the API.

## What to expect

**Phase 1 volume is genuinely unpredictable.** Find ALL mode has no cap, and how many businesses
exist under six trade categories across thirty Texas cities is not something the plan block can know
in advance. This is fine, because the run is free — but do not promise anyone a number before it
finishes.

**Phase 1 runtime is long and we have not measured a sweep this size.** The one measured data point
is a single-city, 200-lead run: 200 Austin plumbers took about 27 minutes end to end, of which
roughly 14 minutes was the Maps scrape itself. A 180-pair Find-ALL sweep will take considerably
longer than that, and we have not timed one. Launch it detached, poll, and go do something else.

**Phase 2 hit rates.** From that same real Austin run, with `has_website: true` on the scrape and
owner email plus business-email fallback on the enrichment: 200 leads produced 148 owner names
(74%), 48 verified owner emails (24%), 54 business emails (27%), and 102 leads with an email of some
kind (51%). LocalPipe publishes platform-wide rates of 75% owner name, 60% combined email, 20% owner
phone and sub-1% bounce; those are the vendor's own figures, not something this repo measured. The
one thing we did measure came in at the published owner-name rate and well under the published
combined-email rate, which is what you should expect from a trades vertical.

Phase-2 hit rates on a territory slice will differ from that Austin baseline in ways you cannot
predict from the census, because the census tells you nothing about a business's web footprint
beyond whether it has a website at all. If a slice comes back thin, the usual cause is a market
full of operators with no real online presence, and the fix is `want_general_email: true` with the
fallback off so you catch the `info@` addresses too.

**Field coverage in the census is not guaranteed.** Some Google listings have no coordinates, no
review count, or a blank city. The density script counts and reports how many rows it had to skip;
believe that number rather than assuming the whole file is clean.

## The outreach angle

Territory data is a planning artifact first and a messaging artifact second, and it is worth being
straight about that. The primary return on this play is that you stop paying a rep to drive through
a market with 22 qualifying businesses in it. That value does not depend on any outreach at all.

The secondary use is that phase 2 gives a rep a list where they can see the whole block. When you
know there are 41 roofers within a mile of an intersection and you have owner names for most of
them, the opener writes itself — you are in the neighbourhood Thursday, you are already talking to
three shops on that street, do they want fifteen minutes. That is the standard field-sales density
play and this data supports it well.

Whether that framing outperforms a generic opener on this specific data, we have not tested. There
is no A/B result behind it and we are not going to invent one. What is documented is the underlying
territory-design principle: geographic segmentation is recommended precisely where reps need local
market knowledge and where travel is a real cost, which is the situation this play creates data for.

Positioning-wise, the honest pitch to a sales leader is LocalPipe's own: there is no Apollo for
local, and a complete census of a metro's trade businesses is not something you can pull out of a
B2B database built around corporate email domains. The census being free is the part that closes
the argument.

## Watch out for

**`max_leads` truncates by file order, not by quality.** The engine caps with a plain slice of the
first N leads. If your CSV is in scrape order, `max_leads: 300` enriches an arbitrary 300, not the
best 300. That is why the slice script sorts by `review_count` descending before writing — sort
first, then cap, or filter harder and drop the cap entirely.

**`city` is the business's address city, not your search location.** A Frisco search returns
businesses whose listed address says Plano, McKinney or Little Elm. Counts-by-city therefore reflect
where businesses actually are, which is what you want for territory design but is not the same as
"leads returned per search location." Always take your slice strings from the counts table.

**Deduplication happens within a run, not across runs.** Phase 1 dedupes on `place_id` so a business
surfacing under both "plumber" and "general contractor" in two adjacent cities appears once. If you
re-run the census later to refresh it, that new run knows nothing about the old one — do not enrich
both outputs without deduping them yourself first.

**`filters.is_claimed` silently does nothing.** It is not a server-side filter. The engine now warns
and drops it. Use `post_filters.is_claimed`, which is applied after the scrape and before
enrichment, so it still saves credits. Any unrecognised key in `filters` is dropped with a loud `!`
in the plan block — read the plan block.

**Never set `filters.has_phone: false`.** It excludes every listing that *has* a phone, which is the
opposite of what everyone assumes it does. The engine strips it and warns, but do not rely on that.

**`radius_km` only applies to ZIP and postcode locations.** If your `locations` are city names, as
they are in this spec, setting `radius_km` does nothing at all. Switch to ZIPs if you need radius
control over a territory boundary.

**Empty `filters` in phase 1 means you scrape everything, including the noise.** Single-review
listings, dead businesses, and virtual offices all come back. That is correct for a census and wrong
for a call list, which is exactly why the phase-2 slice exists. Do not skip the slice and point a
CSV job at the raw census.

**`business_email` is unverified.** `owner_email` is verified; `business_email` is not, on
credit-based plans. When you hand the territory list to a rep, say which column is which, or the
first send will teach them the hard way.

**Phase 1 leaves the enrichment columns in `results.csv` empty.** `owner_name`, `owner_email` and
the rest are written as blank and `enriched` reads `no` for every row. That is the expected output
of a scrape-only run, not a failure.

---

Related: [../docs/reference/job-spec.md](../docs/reference/job-spec.md) ·
[../docs/how-to/control-costs.md](../docs/how-to/control-costs.md) ·
[../docs/how-to/enrich-existing-csv.md](../docs/how-to/enrich-existing-csv.md) ·
[../jobs/examples/03-metro-sweep-multi-trade.json](../jobs/examples/03-metro-sweep-multi-trade.json)
