# No-website rebuild

This play is for web-design shops, Squarespace/Webflow freelancers, and local marketing agencies
whose product is a first website — not a redesign. You are selling the thing the prospect visibly
does not have, which removes the hardest step in agency prospecting: proving a gap exists. The
list is built from a single server-side filter, `has_website: false`, and the pitch writes itself
from the filter. What this play costs you in exchange is enrichment yield, and that trade is the
whole subject of this document.

## The signal

`filters.has_website: false` asks Google Maps for businesses whose listing carries no website
link. That is a stronger buying signal than most firmographic filters because it is a statement of
fact about the prospect's current stack rather than an inference about their intent. The business
is operating, taking calls, and accumulating reviews with no owned web presence at all.

Pair it with `min_reviews` to separate a real business from a dead pin. A shop with 10+ reviews and
no website is demonstrably transacting; a shop with zero reviews and no website is more often a
defunct listing, a home address, or a duplicate. Review count is the cheapest liveness proxy the
API offers, and because it is server-side you never pay a credit for the listings it removes.

On market size, be careful with the numbers you have probably seen quoted. Published estimates of
the share of US small businesses with no website land somewhere between 17% and 28%, and every
such figure this playbook is aware of was published by a company that sells websites or website
services. Treat the range as directionally useful and structurally upward-biased — the vendors
have an interest in the number being large, and the samples are usually self-selected survey
panels rather than a census. The honest version for your own planning is: it is a real and
sizable segment, and the only reliable count for *your* market is the one this play produces.

## The job spec

Five verticals across a mid-size metro. Copy it to `jobs/tulsa-no-website.json` and edit the
queries and locations; everything else is the shape you want for this play.

```json
{
  "name": "tulsa-no-website",
  "search": {
    "queries": ["hair salon", "nail salon", "auto repair shop", "landscaper", "restaurant"],
    "locations": [
      "Tulsa, OK", "Broken Arrow, OK", "Owasso, OK",
      "Jenks, OK", "Bixby, OK", "Sand Springs, OK"
    ],
    "limit": 60,
    "filters": { "has_website": false, "min_reviews": 10 },
    "relevance_filter": "off",
    "resolve_categories": true
  },
  "post_filters": {
    "require_phone": true,
    "exclude_name_contains": [
      "great clips", "supercuts", "sport clips",
      "jiffy lube", "midas", "subway", "mcdonald"
    ]
  },
  "dedupe": true,
  "enrich": {
    "enabled": true,
    "want_email": true,
    "want_phone": false,
    "want_general_email": true,
    "general_email_fallback_only": false,
    "decision_maker_title": null,
    "require_website": false,
    "max_leads": 300
  }
}
```

Three of those settings are load-bearing and are not defaults you can skim past.

**`enrich.require_website` MUST be `false`.** Setting it to `true` alongside
`filters.has_website: false` deletes 100% of your list. The two settings are exact opposites:
the scrape asks for businesses with no website, then `require_website` drops every lead that has
no website, and what survives is nothing. You will have paid nothing in credits — enrichment
never fires — but you will have burned the entire scrape and produced an empty CSV that looks
like a market with no prospects in it. The engine does try to catch this: `load_job` detects the
contradiction and prints `! has_website:false + enrich.require_website:true would discard EVERY
lead — forcing require_website:false` in the plan block. **In the current engine that warning
prints but the correction does not actually take effect** — `load_job` writes the fix onto the raw
job dict and then overwrites `job["enrich"]` with a merged copy built before the fix, so the
effective value stays `true` and `phase_enrich_submit` still drops every lead. Do not rely on the
guard. Write `"require_website": false` yourself, or omit the key entirely (the default in
`DEFAULT_ENRICH` is already `false`). If you ever see that `!` line in your plan block, treat it
as a hard error and fix the spec before running.

**`post_filters.require_phone: true`** keeps only leads with a listed business number. In a
segment with no website, the phone line is frequently the only channel that exists at all, so a
lead without one is close to uncontactable. Post-filters run after the scrape and before
enrichment, so this saves credits rather than costing them.

**`general_email_fallback_only: false`** is a deliberate reversal of the usual setting. Normally
you only reach for the business email when the owner email misses. Here, owner email misses often
enough that you want both attempted on every lead — the marginal cost is 1 credit and the business
email is frequently the only address that comes back.

## The ceiling

The batching first, because it determines nothing about cost but everything about runtime:

| Quantity | Value |
|---|---|
| Keywords | 5 |
| Locations | 6 |
| Keyword × location pairs | 30 |
| `/maps-search` requests | 1 |
| `limit` per pair | 60 |
| Maximum leads scraped | 30 × 60 = 1,800 |

Five queries fits the 5-query cap and six locations fits the 25-location cap, so all 30 pairs go
out in a **single** request. Scraping is free on all plans, so those 1,800 leads cost nothing.

Credits are charged only at enrichment, and only on leads the spec actually submits:

| Component | Rate | Applies |
|---|---|---|
| `want_email` (owner email) | 2 credits | yes |
| `want_general_email` (business email) | 1 credit | yes |
| `want_phone` (owner direct phone) | 10 credits | no, in this spec |
| **Credits per lead** | **3** | |

`enrich.max_leads: 300` caps submissions at 300 regardless of how many of the 1,800 survive the
scrape and the post-filters, so:

> **300 leads × 3 credits = 900 credits maximum.**

That is a ceiling, not a bill. Credits are charged only when data is actually found, and in this
segment a meaningful share of leads will return nothing on both fields and cost nothing.

**900 is under 1,000, so this spec runs without asking for approval.** Two common variations are
not:

| Variation | Credits per lead | Billable leads | Ceiling | Approval |
|---|---|---|---|---|
| As written above | 3 | 300 | 900 | no |
| Same list, `want_phone: true` | 13 | 300 | 3,900 | **yes** |
| Remove `max_leads`, phones on | 13 | 1,800 | 23,400 | **yes** |
| `"limit": "all"`, no `max_leads` | 3 or 13 | unbounded | unbounded | **yes** |

Anything over 1,000 credits, and anything the plan block reports as `unbounded`, needs an explicit
yes before it launches. The phone variation is not a rounding error — turning `want_phone` on
multiplies the per-lead cost by more than four. See [the outreach angle](#the-outreach-angle) for
why you might still want it here specifically.

## Running it

```bash
python3 engine/lp.py plan jobs/tulsa-no-website.json
```

Read the plan block before anything else. Confirm three things: `FILTERS` shows
`{'has_website': False, 'min_reviews': 10}`, there is **no** `!` warning line about
`require_website`, and no category resolved with `! low confidence`. If a category came back
uncertain, check what it will actually search before you spend the run:

```bash
python3 engine/categories.py resolve "hair salon" "nail salon" "auto repair shop"
```

Then launch it detached and poll to completion:

```bash
python3 engine/lp.py run jobs/tulsa-no-website.json --detach
python3 engine/lp.py status
```

`status` is short and safe; call it every 30–60 seconds. Expect a real wait — on the one fully
measured production run in this repo (200 Austin plumbers), the whole chain took about 27 minutes
with roughly 14 of those in the Maps scrape alone. A job still queued after 20 minutes is normal
fair-share queueing and the log says so. Do not treat the run as finished until you see `[DONE]`
or `[FAILED]`.

When it lands:

```bash
python3 scripts/preview_csv.py runs/tulsa-no-website-<stamp>/results.csv
```

If anything interrupts the run — laptop sleep, a killed shell, a `!! COUNT MISMATCH` in the log —
resume it rather than re-running. Resume re-submits only the gap and never double-bills:

```bash
python3 engine/lp.py resume runs/tulsa-no-website-<stamp> --detach
```

## What to expect

Here is the structural problem with this play, stated plainly: **owner-email discovery generally
keys off a domain.** Enrichment finds a person's address by working outward from the company's web
footprint — the site itself, its mail records, the pages and profiles that link to it. A business
with no website has removed the primary input to that process. That makes the no-website segment
the single hardest enrichment target in the LocalPipe surface area, and it is hard for a reason
that no amount of retrying will fix.

So the yields you should carry into this play are lower than the yields you have seen elsewhere,
and the honest position is that this repo does not have a measured hit rate for the no-website
segment specifically. What it has is a bracket:

| Reference point | Owner name | Owner email | Business email | Any email |
|---|---|---|---|---|
| Measured run, 200 Austin plumbers, `has_website: true` | 74% | 24% | 27% | 51% |
| LocalPipe's published platform-wide rates | 75% | — | — | 60% combined |

The measured run is the *website-having* segment — the exact inverse of this play — so read it as
an upper bound, not a forecast. LocalPipe reports platform-wide figures of 75% owner name, 60%
combined email, 20% owner phone, and sub-1% bounce; those are vendor-published marketing claims
across the whole platform, not measurements of this filter, and this playbook does not treat them
as measured fact. Expect this play to land below both rows on every email column. How far below is
untested. The first run you do is the measurement, and you should size it accordingly — the
`max_leads: 300` cap in the spec above exists partly so that the first run is a priced experiment
rather than a bet.

Owner *name* should hold up better than owner email. Names come from Secretary of State filings,
BBB records, Facebook and Instagram pages, and review-response signatures — sources that do not
require a domain. A run that returns a strong name column and a thin email column is the expected
shape here, not a failure, and it is directly usable: a name plus a business phone is a complete
outreach record for this segment.

Which is the argument for `want_phone: true`. If email is structurally weak and phone is the
channel the prospect actually uses, buying the direct phone may be the rational move even at 10
credits versus 2 — but say the number out loud before you do it. Per lead, owner email plus
business email is 3 credits; adding the owner phone makes it 13. That is not a tweak to the spec,
it is a different budget, and on a 300-lead run it is the difference between 900 and 3,900
credits. Test the cheap version first, look at what your actual email yield was, and only then
decide whether the phone is worth 4.3× the per-lead cost for your close rate.

## The outreach angle

This segment converts on a different message than a redesign pitch, because the objection you are
overcoming is not "my current site is fine." Survey figures circulated by website vendors put the
top reasons small businesses give for having no site at roughly 35% "too small to need one," 27%
"a website isn't relevant to my industry," and 26% cost. Those are vendor-published survey
numbers, not measured fact, and they carry the same self-selection caveat as the market-size range
above — but the *ordering* is the useful part, and it is counterintuitive.

**Price is not the main objection.** It is third. The dominant objection is a self-assessment —
"we're too small for that" — followed closely by a category judgment, "that's not how business
works in my trade." Both are beliefs about relevance, not about budget. An opening email that
leads with a cheap price is answering the third-most-common objection and implicitly conceding the
first one, since a discount is what you offer someone who already wants the thing.

What works against a relevance objection is local, specific, and concrete. You already hold the
material for it, because the scrape returned it: the business name, its category, its city, its
star rating and review count. A business with 60 reviews at 4.7 stars and no website is not too
small to need one, and you can say so with their own numbers in the first line. The review count
is the argument — it is evidence, sourced from the prospect's own listing, that demand already
exists and is currently landing somewhere other than a property they own.

Against the "not relevant to my industry" objection, the useful frame is what the Google Business
Profile is already doing without a site behind it, and what it cannot do: take a booking, show a
price, hold a photo gallery the owner controls, or capture the searcher who wanted to compare
before calling. That is a conversation about their existing traffic, not about web design.

Two practical notes on channel. First, given the email yield discussed above, plan for phone or
walk-in as a primary channel and email as the follow-up, which is the reverse of how most agency
sequences are built. Second, `owner_email` is verified and `business_email` is not on
credit-based plans — send to the verified column first and treat the unverified one as a
lower-priority list, or you will damage your sending domain chasing the segment with the weakest
data. See [../docs/reference/credits.md](../docs/reference/credits.md) for what each field costs
and [../docs/explanation/compliance.md](../docs/explanation/compliance.md) before you send.

## Watch out for

**`enrich.require_website: true` deletes the entire list.** Covered above and repeated here
because it is the one mistake that produces a plausible-looking empty result. The engine's guard
warns but, in the current code, does not actually correct the value. Set it to `false` explicitly.

**Never write `filters.has_phone: false`.** It reads as "exclude listings with a phone," which
excludes essentially everything you want. The engine strips it and logs a warning, but do not put
it there. If you want to require a phone, use `post_filters.require_phone: true`, which is what
the spec above does.

**`filters.is_claimed` silently does nothing.** `is_claimed` is not in the engine's
`VALID_FILTERS`, so it is dropped from the server-side filter set with a `!` warning in the plan
block. Use `post_filters.is_claimed` instead. This matters for this play: unclaimed listings
correlate with no website, and they are also the least reachable prospects on the list, so you may
want `post_filters.is_claimed: true` to keep only owners who have at least engaged with their
Google presence.

**`limit` is per keyword × location pair, not a total.** The spec above reads `60` and produces up
to 1,800. Multiply before you run, every time.

**Franchise noise.** Chain locations of salons, quick-lube shops, and fast food frequently show no
website on the individual listing because the brand runs one site centrally. They are not
prospects — nobody at a Great Clips location is buying a website from you — and they will sit in
your list looking like qualified leads. The `exclude_name_contains` list in the spec handles the
obvious national brands; add the regional chains in your own market after you see the first run's
output.

**Zero-review listings are mostly noise.** Without `min_reviews`, a no-website search returns a
large tail of defunct pins, home-based duplicates, and listings auto-generated from other data.
`min_reviews: 10` is a reasonable floor; drop it to 5 if your metro is small and the run comes
back thin, but do not drop it to zero.

**Address ambiguity in enrichment.** With no website to key on, enrichment falls back to business
name plus location. Generic names ("Elite Auto," "Bella Nails") in a metro with several similarly
named businesses are the cases most likely to return nothing or return the wrong person. Spot-check
the generic-name rows in your CSV before loading them into a CRM.

---

Related: [../docs/reference/job-spec.md](../docs/reference/job-spec.md) ·
[../docs/how-to/control-costs.md](../docs/how-to/control-costs.md) ·
[../docs/how-to/troubleshooting.md](../docs/how-to/troubleshooting.md) ·
[../jobs/examples/02-no-website-webdesign.json](../jobs/examples/02-no-website-webdesign.json)
