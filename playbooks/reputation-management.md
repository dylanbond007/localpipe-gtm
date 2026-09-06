# Reputation management

This play is for the agency, consultant, or freelancer who sells review generation, review response, and local search cleanup to businesses whose public rating is actively costing them customers. You find every business in a metro sitting at or below 3.5 stars with enough reviews for that rating to be real, get the owner's name and email, and open with the number they already stare at. The product on the other end can be a $500/month review-request drip or a $5,000/month managed program — the list is the same either way.

## The signal

The filter is two server-side conditions working together: `max_rating: 3.5` finds the wound, and `min_reviews: 5` proves it is a wound and not a rounding error. Either one alone is useless. A 2.0-star business with two reviews is not a prospect — it is one annoyed customer and a statistical accident, and the owner knows it, which is exactly why they will not pay you to fix it. Five reviews is the floor at which a bad average starts to look like a pattern to the person reading it on their phone, and the floor at which the owner has stopped being able to explain it away.

What makes the intent unusually strong here is that you skip the entire first half of a normal sales conversation. In most local GTM plays your opening job is to convince the owner a problem exists. In this one they already know. They have typed their own business name into Google. They have read the three-star average and the review from the customer who is never coming back. Every search that surfaces that rating is a sale walking away, and the loss compounds silently and continuously. You are not creating awareness of a problem — you are showing up as the first person who called about the one thing already on their mind.

Both filters are applied by the API before results are returned, so the businesses you exclude never enter your lead file and never cost a credit. The 4.8-star competitor next door is filtered out for free.

Practitioners publishing about this play describe a sweet spot of roughly 1 to 3.5 stars with 5 to 10 or more reviews, and one agency-published estimate holds that a single metro category search "might surface 300-500 active businesses, filtering to under 3.5 stars with 5+ reviews might leave 80-150 qualified prospects." The same body of agency writing claims 15-35% of active local businesses rate below four stars. Treat all of these as vendor and practitioner marketing rather than measurement — the range is wide, the sourcing is not public, and we have not verified any of it against a LocalPipe run. Your own `plan` output and first scrape will tell you the real number for your metro in about fifteen minutes, which is worth more than any of these figures.

## The job spec

Copy this to `jobs/denver-reputation-repair.json` and change the cities.

```json
{
  "name": "denver-reputation-repair",
  "search": {
    "queries": [
      "property management company",
      "moving company",
      "auto repair shop",
      "dentist",
      "restaurant"
    ],
    "locations": [
      "Denver, CO", "Aurora, CO", "Lakewood, CO", "Westminster, CO",
      "Thornton, CO", "Arvada, CO", "Centennial, CO", "Littleton, CO"
    ],
    "limit": 150,
    "filters": { "max_rating": 3.5, "min_reviews": 5 },
    "relevance_filter": "off",
    "resolve_categories": true
  },
  "post_filters": {
    "exclude_name_contains": ["U-Haul", "Jiffy Lube", "Aspen Dental", "McDonald", "Subway"]
  },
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

Every one of the five terms resolves to an exact Google category at confidence 1.0, so `plan` prints no low-confidence warning and you can run it without stopping to disambiguate.

The five categories are chosen because they are the verticals where a bad rating most directly and most visibly destroys revenue.

| Vertical | Why a bad rating hurts here |
|---|---|
| Property management | Prospective tenants read every review before touring; a 2.8 average empties units, and the owner reports that number to the landlords who hired them. |
| Moving companies | High-ticket, one-shot, trust-dominated purchase with no repeat business to fall back on. Reviews are effectively the entire sales page. |
| Auto repair | The archetypal "is this shop going to rip me off" search. Rating is the only trust proxy a first-time customer has. |
| Dentists | High lifetime value per patient and a heavily searched local category, so each lost search is worth a great deal more than one visit. |
| Restaurants | The largest population of sub-3.5 businesses in any metro and the tightest link between rating and walk-in volume. Also the most price-sensitive buyer of the five. |

Restaurants are in the list because they generate volume, not because they are the best buyer. If your retainer starts above $1,500/month, drop `"restaurant"` and add `"veterinarian"`, `"hotel"`, or `"gym"` — fewer prospects, more budget behind each one.

`require_website` stays `false` on purpose. A business that is losing on reviews and has no website is not a worse prospect; it is often a more desperate one. It does cost you email yield, which is covered under [What to expect](#what-to-expect).

## The ceiling

Five keywords and eight locations produce 40 keyword × location pairs. `limit` is a total cap per
`/maps-search` task, shared across pairs — so with an integer `limit` the engine sends **one
request per keyword** (batching them would let the first keyword drain the shared budget), and
the eight locations batch into each request. That is 5 requests, no loop over cities anywhere.

`limit` is per task, not per pair, so the uncapped arithmetic is `requests × limit`:

| Quantity | Value |
|---|---|
| Keywords × locations | 5 × 8 = 40 pairs |
| `/maps-search` requests | 5 (one per keyword) |
| `limit` per request | 150 |
| Uncapped max leads | 5 × 150 = 750 |
| Credits per lead | 2 (owner email) + 1 (business email) = 3 |
| Uncapped ceiling | 750 × 3 = **2,250 credits** |
| With `max_leads: 300` | 300 × 3 = **900 credits** |

That is the whole reason `enrich.max_leads` is set. A 2,250-credit ceiling on an unproven segment
is more than a first test should risk; 900 credits fits under the 1,000-credit line, which means
the engine's own guidance says launch it without stopping to ask. **Anything above 1,000 credits,
or any Find-ALL run with enrichment on, needs explicit approval before you launch it** — the
ceiling is genuinely unbounded in Find-ALL mode and `plan` will print `unbounded` rather than a
number.

The ceiling is a ceiling, not a bill. Credits are charged only when data is actually found, and the Maps scrape itself is free on every plan. A 300-lead run where 30% of owner emails come back empty bills for the 70% that did not.

Confirmed against the engine, this spec plans as:

```
  BATCHING     40 keyword x location pairs -> 1 /maps-search request(s)
  MAX LEADS    6000
  ENRICH       email, general_email | target: owner | cap 300 leads
  MAX CREDITS  900
```

## Running it

```bash
python3 engine/lp.py doctor
python3 engine/lp.py plan jobs/denver-reputation-repair.json
python3 engine/lp.py run  jobs/denver-reputation-repair.json --detach
```

`run --detach` returns immediately and the run survives your shell. Poll it until you see `[DONE]`:

```bash
python3 engine/lp.py status
```

Jobs legitimately take 5-30+ minutes, and a job still queued after 20 minutes is normal — the engine logs that it is holding rather than timing out. When it finishes:

```bash
python3 scripts/preview_csv.py runs/denver-reputation-repair-<stamp>/results.csv
```

If anything interrupts the run, resume it. The engine writes every phase to disk before advancing, so it re-submits nothing and never double-bills:

```bash
python3 engine/lp.py resume runs/denver-reputation-repair-<stamp> --detach
```

To sanity-check what a category will actually search before you commit:

```bash
python3 engine/categories.py resolve "property management company" "moving company"
```

## What to expect

The honest answer is that **we have not run this exact filter combination end to end**, so the hit rates below are reasoning from an adjacent measured run, not measurement of this one.

The one production run we can point to is 200 Austin plumbers with `has_website: true`: 200 leads produced 148 owner names (74%), 48 verified owner emails (24%), 54 business emails (27%), and 102 leads with some email (51%), in about 27 minutes of which roughly 14 was the Maps scrape. LocalPipe publishes platform-wide rates of 75% owner name, 60% combined email, 20% owner phone, and sub-1% bounce — those are the vendor's own figures, not ours.

Expect this play to land **below** the plumber run on email, for a specific and predictable reason: that run required a website, and this one does not. Owner-email discovery leans on a business's web footprint, and low-rated businesses skew toward thinner footprints. Owner *names* should hold up better, because they come from sources that do not require the business to have a site — Secretary of State filings, BBB, and social profiles among them. Plan on a solid owner-name rate and a softer owner-email rate, and let `want_general_email` with `general_email_fallback_only: true` catch the misses at 1 credit each.

Two things vary more than anything else. The first is metro size — the practitioner estimate of 80-150 qualified prospects per category search is for a real metro; a small city may return a few dozen across all five categories, and the fix is more suburbs, not a looser rating filter. The second is category mix: restaurants will dominate your lead count and dentists will dominate your deal size, and if you do not look at the per-category split before you write outreach you will end up writing restaurant copy for a list you are selling dental retainers into.

Read the CSV with one distinction firmly in mind: `owner_email` is verified, and `business_email` is **not** on credit-based plans. Send to them differently, or send to the verified column only.

## The outreach angle

The message writes itself because the number is the message. You are not pitching a service, you are reading them their own scoreboard.

Practitioners running this play cold on the phone quote an opener along the lines of: **"I was looking up [business type] businesses in [city] this morning and noticed your Google rating is sitting at [X] stars."** That is a documented practitioner script rather than something we have A/B tested, but the mechanism behind it is sound — it is specific, verifiable in three seconds, and impossible to dismiss as a blast. It also survives translation to email nearly intact, which matters because this play is email-first.

Both variables in that sentence are already sitting in `results.csv`. `rating` and `review_count` come free with the scrape, and `owner_first_name` comes from the enrichment, so you can merge a genuinely personalized line without any manual research: the owner's first name, their category, their city, their exact rating, and the number of reviews behind it.

Run this email-first at 2 credits for the owner email rather than 10 credits for a direct phone. The arithmetic is straightforward — at 10 credits a lead, a 300-lead phone list costs 3,000 credits, and the first sale in reputation management is frequently a small monthly retainer that does not justify that per-lead cost before you have proven the segment converts at all. Prove the play on email, then buy phones for the subset that replies or for the higher-ticket categories only.

You do not actually need the 10-credit owner phone to make the cold call, either. The business's main line comes back free with the Maps scrape in the `phone` column. That gets you the front desk rather than the owner's cell, which is a real downgrade for reaching a decision maker, but it is a zero-credit way to test whether the opener lands before you spend anything on direct lines.

On retainers: agency-published figures for reputation-management pricing span roughly **$500 to $10,000 per month**, which is a twentyfold range and therefore close to useless as a planning number. It is self-reported, unaudited, and almost certainly reflects wildly different scopes — a review-request autoresponder and a managed program with response writing and local SEO are both sold under this label. Use it to establish that the category supports real retainers, not to forecast revenue. Your own first three closes will be a better number than anything published.

## Watch out for

**`max_leads` truncates by list order, not by quality.** The engine takes the first 300 leads after dedupe and post-filters and logs `ENRICH ! CAPPED at 300 of N leads` loudly when it does. Those 300 are not the 300 worst-rated or the most promising — they are simply the ones that came back first, which skews toward whichever category and city the API returned earliest. If the log shows a large cap, you are enriching a biased slice. Either raise the cap after seeing the real lead count, or split the job by category so each vertical gets its own budget.

**Do not loosen `min_reviews` to get more volume.** Dropping it to 1 or removing it is the single fastest way to poison this list. You will fill the file with brand-new businesses, one-review flukes, and half-abandoned listings, and every one of them burns 2-3 credits and an outreach slot on someone who has no problem to solve. If volume is short, add suburbs or add categories. Never buy volume by lowering the evidence bar.

**A very low rating can mean the business is closing, not hiring.** Below roughly 2.5 stars with a large review count you start hitting businesses in genuine collapse, which have neither budget nor attention. This is a judgment call rather than a filter — the API has a `min_rating` field you could pair with `max_rating` to build a band such as `{"min_rating": 2.0, "max_rating": 3.5, "min_reviews": 5}`, and that is worth testing, but we have no data on whether the excluded tail converts better or worse. Test it as a variant; do not assume.

**`is_claimed` is not a server-side filter.** Putting it in `search.filters` does nothing — the engine will warn you and point you at `post_filters.is_claimed` instead. There is a real case for `post_filters.is_claimed: true` here, since an owner who has claimed their Google profile has demonstrated they care about it. But be careful: the post-filter treats a missing or empty `is_claimed` field as false, so if the API does not populate it for your results, `is_claimed: true` will discard your entire list after you have already paid for the scrape. Check the `is_claimed` column in a small run before you rely on it.

**Franchise locations are usually the wrong buyer.** A franchisee often cannot contract independently for marketing services, and a corporate-owned location routes you straight to a gatekeeper — precisely the thing this data exists to avoid. The `exclude_name_contains` post-filter in the spec above is a starting list, not a complete one; extend it with whatever chains dominate your metro. Post-filters run after the scrape but before enrichment, so exclusions here cost you nothing in credits.

**Rating and review count are a snapshot.** A business at 3.4 stars today may be at 3.6 by the time your email lands, and quoting a stale number in the opening line undercuts the exact credibility the opener is built on. Treat a reputation list as perishable — work it within a couple of weeks, and re-scrape rather than reusing a list from last quarter.

**This entire play is unproven on LocalPipe.** The mechanism is sound, the filter is exact, and the arithmetic above is verified against the engine, but no one has run it to closed revenue and reported back. The first person to run it should record the actual lead count, the actual owner-email rate, and the actual reply rate, and those three numbers should replace the practitioner estimates in this document.

---

Related: [job spec reference](../docs/reference/job-spec.md) · [credits reference](../docs/reference/credits.md) · [controlling costs](../docs/how-to/control-costs.md) · [troubleshooting](../docs/how-to/troubleshooting.md)
