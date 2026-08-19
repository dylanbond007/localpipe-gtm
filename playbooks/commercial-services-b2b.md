# Commercial services selling to local businesses

This play is for the janitorial company, the commercial cleaning contractor, the HVAC
maintenance firm, and the landscaping outfit that holds year-round grounds contracts. You do not
sell to homeowners. You sell recurring service agreements to the people who run buildings, and
the thing you are selling is predictability: the floors get done every Tuesday night, the
rooftop units get serviced before summer, the lot gets plowed before the staff arrives. Every
other playbook in this folder points LocalPipe at a category because that category is the
business you want to *be*. This one points LocalPipe at a category because that category is the
business you want to *bill*.

That inversion is the whole idea, and it is worth stating plainly before anything else. When a
plumber runs a Maps sweep for "plumber," the results are competitors and the exercise is
useless. When a janitorial company runs a Maps sweep for "dental clinic," every row is a
building with floors, restrooms, waiting-room chairs and a recurring disinfection requirement —
and a person whose job includes signing the cleaning contract. Google Maps is not a directory of
your competitors. It is a census of commercial facilities in your service radius, with an
address, a phone number, a website and a claimed-ownership flag on each one. Most people running
this tool never think to turn it around.

## The signal

The filter here is not a rating threshold or a missing website. The signal is the **facility
type itself**. You are not looking for businesses that are struggling or thriving; you are
looking for businesses that occupy a physical space with a recurring maintenance burden that
someone is already paying for. That last clause matters more than anything else in this
playbook. A dental practice is already paying a cleaning vendor. Your pitch is a displacement
pitch, not a category-creation pitch, and displacement pitches have a much shorter path to a
quote.

LocalPipe's own published material on commercial cleaning lists the facility types with recurring
needs as corporate offices, medical and dental practices, schools, retail, gyms, industrial
warehouses, managed properties, auto dealerships, banks, churches, restaurants and
post-construction sites. That is a vendor-published target list rather than a measured result on
your territory, so treat it as a starting hypothesis about where the recurring dollars sit, not
as evidence that any one of those segments will convert for you. The same material calls out
medical and dental as a premium segment on the grounds that OSHA-compliant protocols and
clinical disinfection command higher rates than general office cleaning, and identifies square
footage, service frequency, facility type and scope as the four things that actually set price.
Again: that is the vendor's framing of the market, and it is a reasonable one, but it is not
something this repo has measured.

Two secondary signals are worth encoding into the spec, and both are real filters the engine
supports.

`has_website: true` is a server-side filter, so it costs you nothing and excludes leads before
they ever reach enrichment. For this play it is close to mandatory: enrichment resolves a named
human by working outward from the business's web presence, and a facility with no site gives the
enrichment almost nothing to work with. You also lose very little — a corporate office or a
dental practice with no website at all is usually too small to hold a recurring contract.

`post_filters.is_claimed: true` is a client-side filter, applied after the scrape and before
enrichment, so it still saves credits. A claimed Google Business Profile means somebody at that
facility actively maintains its presence. For a facility sweep that is a decent proxy for "this
is a real operating location with staff, not a registered address or a stale listing." Note that
`is_claimed` is **not** a server-side filter — putting it in `search.filters` does nothing, and
the engine now warns you and tells you to move it. See
[../docs/reference/job-spec.md](../docs/reference/job-spec.md).

### The decision maker is the point

This is the play that exercises `enrich.decision_maker_title`, and no other playbook in this
folder does. It exists because the person who signs a janitorial contract is almost never the
person Google lists as the owner.

By default, enrichment hunts for the owner. That is correct for a 6-person HVAC shop where the
owner answers the phone. It is wrong for a 40-provider dental group, a corporate office, or a
property management firm holding twelve buildings, where the owner is either a holding company
or someone three layers removed from facilities spend. Setting `decision_maker_title` changes
the target of the search: instead of asking "who owns this business," enrichment asks "who at
this business holds this role." The returned record still uses the same field names —
`owner_name`, `owner_email`, `owner_phone` — plus a `decision_maker_title` column echoing what
you asked for. Do not go looking for a differently-named field; there isn't one.

Which title to ask for depends entirely on the facility:

| Facility type | Title to request | Why |
|---|---|---|
| Corporate office | `Office Manager` | Owns vendor relationships and the office budget |
| Medical / dental practice | `Practice Manager` | Controls clinical vendor spend and compliance |
| Warehouse, industrial, manufacturing | `Facility Manager` | Owns the physical plant |
| School, church, campus | `Facilities Director` | Same role, different title convention |
| Managed property, HOA, commercial RE | `Property Manager` | Holds the contract for multiple buildings |
| Auto dealership | `General Manager` | Dealership GMs run site operations directly |
| Owner-operated retail, restaurant, small gym | leave `null` | The owner really is the buyer |

The engine's job spec takes **one** `decision_maker_title` per run. If you want to try two
titles against the same facility list, you run the job twice with different titles — there is no
array form, and inventing one will just be ignored. LocalPipe's published guidance is that when
multiple title requests for the same business resolve to the same person, you are only billed
once for that person rather than once per request. That is the vendor's billing behavior as they
describe it, not something this repo has independently verified; if you are going to lean on it
to justify a two-title sweep, spot-check your credit balance across the two runs before you
scale the pattern up.

Practically, that means the safe sequencing is: run the facility sweep with the single title that
best fits the dominant facility type in your list, look at your hit rate, and only run a second
title pass if the first one came back thin. Segmenting by facility type into separate jobs — one
job for medical with `Practice Manager`, one for offices with `Office Manager` — is cleaner than
one giant mixed job with a single compromise title, and it costs the same, because credits are
charged per lead enriched, not per job submitted.

## The job spec

### Spec one — the facility sweep

Ten facility categories across ten Denver-metro municipalities. Save to
`jobs/denver-facility-sweep.json`.

```json
{
  "name": "denver-facility-sweep",
  "_comment": "Commercial janitorial. The FACILITIES are the customers, not competitors.",
  "search": {
    "queries": [
      "corporate office", "dental clinic", "medical clinic", "car dealer", "gym",
      "bank", "church", "warehouse", "private school", "veterinarian"
    ],
    "locations": [
      "Denver, CO", "Aurora, CO", "Lakewood, CO", "Centennial, CO", "Littleton, CO",
      "Englewood, CO", "Westminster, CO", "Thornton, CO", "Arvada, CO", "Broomfield, CO"
    ],
    "limit": 25,
    "filters": { "has_website": true },
    "relevance_filter": "moderate",
    "resolve_categories": true
  },
  "post_filters": {
    "is_claimed": true,
    "exclude_name_contains": [
      "Wells Fargo", "Chase Bank", "Bank of America", "U.S. Bank", "PNC",
      "Planet Fitness", "LA Fitness", "Orangetheory", "Anytime Fitness",
      "Aspen Dental", "Banfield", "VCA "
    ]
  },
  "dedupe": true,
  "enrich": {
    "enabled": true,
    "want_email": true,
    "want_phone": false,
    "want_general_email": true,
    "general_email_fallback_only": true,
    "decision_maker_title": "Office Manager",
    "require_website": true,
    "max_leads": 500
  }
}
```

Every one of those ten query strings resolves to an exact Google category at confidence 1.0, so
the plan block will come back with no low-confidence warnings. Verify for yourself with
`python3 engine/categories.py resolve "corporate office" "warehouse" "private school"`.

Note `relevance_filter: "moderate"`. Facility categories like "corporate office" and "warehouse"
are broad enough to pull in adjacent listings, and moderate relevance filtering tightens that up
at the point where results are read back. Leave it `"off"` only if you would rather see
everything and cut it yourself.

### Spec two — the property-manager sweep

Run this alongside the facility sweep, not instead of it. A property management company, a
commercial real estate firm or an HOA board does not represent one building — it represents a
portfolio. One relationship there can put your crew in eight or twelve locations, which is why
this list is worth enriching at a higher effort per lead even though it is a much smaller list.
Save to `jobs/denver-property-managers.json`.

```json
{
  "name": "denver-property-managers",
  "_comment": "Portfolio buyers. One relationship multiplies across every building they manage.",
  "search": {
    "queries": [
      "property management company", "commercial real estate agency",
      "office space rental agency", "condominium complex", "homeowners association"
    ],
    "locations": [
      "Denver, CO", "Aurora, CO", "Lakewood, CO", "Centennial, CO", "Littleton, CO",
      "Englewood, CO", "Westminster, CO", "Thornton, CO", "Arvada, CO", "Broomfield, CO"
    ],
    "limit": 20,
    "filters": { "has_website": true },
    "relevance_filter": "moderate",
    "resolve_categories": true
  },
  "post_filters": { "is_claimed": true },
  "dedupe": true,
  "enrich": {
    "enabled": true,
    "want_email": true,
    "want_phone": false,
    "want_general_email": true,
    "general_email_fallback_only": true,
    "decision_maker_title": "Property Manager",
    "require_website": true,
    "max_leads": 300
  }
}
```

`"homeowners association"` resolves to the taxonomy's `"homeowners' association"` — the
apostrophe is handled for you, so write it the plain way.

## The ceiling

`limit` is **per keyword × location pair**, never a total. Getting this wrong is the single
easiest way to order a run ten times larger than you meant to.

**Facility sweep.** Ten categories against ten cities is 100 pairs. The API caps a single
request at 5 queries and 25 locations, so the engine chunks ten keywords into two groups of
five, keeps all ten locations in one group, and submits **2** `/maps-search` requests — not 100.
At `limit: 25` per pair the theoretical maximum is 100 × 25 = 2,500 leads.

Enrichment is priced per lead at the engine's ceiling figures: 2 credits for a verified owner or
decision-maker email, 1 credit for the unverified business email, 0 for the Maps scrape itself,
which is free on every plan. That is 3 credits per lead. Left uncapped, 2,500 leads would be a
7,500-credit ceiling. `max_leads: 500` clamps it:

```
500 leads × 3 credits/lead = 1,500 credits maximum
```

**1,500 is above the 1,000-credit line, so this spec requires an explicit approval before it
runs.** If you want it to launch without one, drop `max_leads` to 300 and the ceiling falls to
900. If you want the full 500 and you are willing to lose the generic-inbox fallback, turning off
`want_general_email` takes you to 2 credits per lead and a 1,000-credit ceiling exactly.

**Property-manager sweep.** Five categories against ten cities is 50 pairs — and because five
queries and ten locations both fit inside one request's limits, that is a single
`/maps-search` call covering all 50 pairs. At `limit: 20` the maximum is 1,000 leads.
`max_leads: 300` at 3 credits/lead gives:

```
300 leads × 3 credits/lead = 900 credits maximum
```

Under 1,000, so this one launches without a separate approval.

Both figures are ceilings, not bills. Credits are charged only when data is actually found, so a
run that finds a decision-maker email for 40% of its leads costs roughly 40% of the email
portion of the ceiling. Treat the ceiling as the worst case you are authorizing, not the number
you expect on the invoice.

One more arithmetic note, because this is where the play gets expensive. Direct phone numbers
cost 10 credits each at the engine's ceiling. Adding `want_phone: true` to the
property-manager sweep takes it from 3 to 13 credits per lead:

```
300 leads × 13 credits/lead = 3,900 credits maximum
```

That is a four-fold increase for one field. Phones may well be worth it for portfolio buyers,
who are hard to reach by email and easy to reach by phone — but it is a deliberate decision that
needs approval, not a checkbox you tick out of habit. See
[../docs/how-to/control-costs.md](../docs/how-to/control-costs.md).

Confirm the arithmetic yourself before spending anything. `plan` costs zero credits and prints
the exact ceiling.

## Running it

```bash
# Verify setup — zero credits
python3 engine/lp.py doctor

# Confirm the categories resolve cleanly before you spend anything
python3 engine/categories.py resolve "corporate office" "dental clinic" "warehouse" \
  "property management company" "homeowners association"

# Read the plan block. Check MAX CREDITS and look for any "! low confidence" line.
python3 engine/lp.py plan jobs/denver-facility-sweep.json
python3 engine/lp.py plan jobs/denver-property-managers.json

# Launch detached — returns instantly, survives your shell
python3 engine/lp.py run jobs/denver-property-managers.json --detach

# Poll until you see [DONE] or [FAILED]
python3 engine/lp.py status

# Hit rates and send-readiness
python3 scripts/preview_csv.py runs/denver-property-managers-<stamp>/results.csv
```

If the network commands can't see your key, prefix them:

```bash
eval "$(grep -h '^export LOCALPIPE_API_KEY=' ~/.zshrc | tail -1)" && python3 engine/lp.py run jobs/denver-facility-sweep.json --detach
```

If a run is interrupted, `python3 engine/lp.py resume runs/<run> --detach` picks up exactly where
it stopped and re-submits nothing, so you are never double-billed for the same lead. If you
decide mid-run that the list is wrong, `python3 engine/lp.py cancel runs/<run>` stops the
in-flight work and preserves everything already collected.

## What to expect

**This play has not been measured.** The only end-to-end production run this repo can point to is
a different shape entirely: 200 Austin plumbers with `has_website: true`, which returned 200
leads, 148 owner names (74%), 48 verified owner emails (24%), 54 business emails (27%), and 102
leads with some email (51%), in about 27 minutes of which roughly 14 was the Maps scrape. That
was an owner-targeted run against small owner-operated trades — close to the easiest case for
this kind of enrichment. It tells you the machinery works and gives you a rough sense of runtime.
It does not tell you what a `decision_maker_title` run against dental clinics will return.

Here is what to reason about instead of a number I don't have.

Expect the *lead* side to be strong. Facility categories are densely and accurately mapped in
Google Maps, and `has_website: true` plus `is_claimed: true` will still leave you with a large
list. The uncertainty is entirely on the enrichment side.

Expect title-targeted enrichment to behave differently from owner enrichment, and be honest that
the direction is not obvious in advance. There is an argument it does worse: an owner's name is
frequently in the business name itself, on the Secretary of State filing, and on the "about"
page, whereas an office manager may appear nowhere public. There is an argument it does better:
larger facilities have staff pages, LinkedIn presence and press mentions that a two-person shop
never generates. Which effect dominates will vary by segment, and the only way to find out for
your territory is to run one capped job and look.

LocalPipe publishes platform-wide rates of 75% owner name, 60% combined email and 20% owner
phone, with a sub-1% bounce rate. Those are the vendor's aggregate figures across all customers
and all verticals, not a measurement of this play, and the one run in this repo landed below the
email figure. Use them as an order-of-magnitude sanity check, nothing more.

Runtime scales mostly with the Maps scrape, which is the slow phase. A 500-lead facility sweep is
a reasonable afternoon; the engine polls without any timeout and a job still queued after 20
minutes is normal fair-share behavior, not a hang.

The one thing you should treat as certain is the email distinction, because it is a property of
the API and not a statistic: `owner_email` is verified, `business_email` is not. On credit-based
plans the generic inbox is returned unverified, so a cold sequence that blasts every
`business_email` row will find bounces. Segment your sends by which column is populated. Run
`python3 scripts/preview_csv.py` on the results and it will tell you exactly how many rows fall
in each bucket.

## The outreach angle

The reason this segment responds is that you are not asking anyone to want something new. Every
building on your list already has a cleaning vendor, an HVAC service agreement or a landscaping
contract. Somebody signed it, and in a lot of cases that somebody is quietly unhappy with it —
crews that skip, invoices that creep, a rotating cast of unfamiliar people with keys. Your
opening is not "do you need cleaning." It is "when does your current agreement come up for
renewal."

Three things follow from that.

**Name the facility, not the industry.** The whole value of running the sweep by facility
category is that you know what kind of building you are writing to. A note to a dental practice
that mentions operatory turnover and OSHA-compliant disinfection protocols reads as though it was
written by someone who has cleaned a dental practice. A note to a warehouse that mentions dock
areas, high-bay lighting and floor scrubbing does the same. Generic "commercial cleaning
services" copy wastes the one advantage this list gives you. LocalPipe's own material identifies
medical and dental as the premium segment specifically because compliance-grade protocols command
higher rates — which is a vendor claim about pricing, but it is also a straightforward reason to
lead your medical outreach with compliance language rather than price.

**Quote in their units.** Square footage, frequency, facility type and scope are the four
variables the vendor's material names as the actual price drivers, and they are also the four
things a facility manager already has in their head. An email that says "I can quote you in a day
if you tell me square footage and how many nights a week" asks for something the recipient can
answer without a meeting. That is a much lower-friction ask than "do you have 30 minutes."

**Write to the title you targeted.** This is where `decision_maker_title` pays off twice: once by
finding the right human, and once by telling you how to address them. A message to a Practice
Manager should talk about not disrupting patient hours and about audit-ready documentation. A
message to a Property Manager should talk about one invoice across their whole portfolio, one
point of contact, and consistent standards between buildings — because portfolio consolidation is
the thing that actually makes their week easier. Those are different emails, and sending the
office-manager version to a property manager throws away the reason you segmented in the first
place.

The property-manager sweep deserves its own patience. It is a smaller list with a longer cycle
and a much larger prize; a single portfolio relationship can be worth more than the entire
facility list. Do not judge it by reply rate on the first send.

Every one of these angles is reasoning about the segment, not a tested sequence. Nothing in this
repo has measured reply rates for any of it.

## Watch out for

**Do not sanity-check your list against your own category.** If you are a janitorial company and
your results are full of janitorial companies, you have run the ordinary version of this tool and
built a competitor list. The results *should* look like nothing you recognize — offices, clinics,
dealerships, warehouses. That is the play working.

**National chains are dead weight.** A Chase branch, a Planet Fitness franchise and an Aspen
Dental location are all real facilities with real cleaning needs, and all three are covered by a
contract signed at corporate. The local manager cannot buy from you. That is what
`post_filters.exclude_name_contains` in the facility spec is for, and it runs before enrichment,
so excluded rows never cost a credit. Build the exclusion list for *your* market — the one above
is illustrative, not exhaustive, and it will miss regional chains you know by name.

**`filters.is_claimed` silently does nothing.** `is_claimed` is not in the server-side
`VALID_FILTERS` set. Put it in `search.filters` and the engine drops it with a loud `!` warning
in the plan block and tells you to use `post_filters.is_claimed` instead — but only if you
actually read the plan block. This is exactly why step 2 of the protocol exists.

**`decision_maker_title` is one title, not a list.** There is no array form. Two titles means two
runs. And whatever you set, the results still land in the `owner_*` columns — do not write a
parser looking for a `manager_email` field, because there isn't one.

**Asking for the wrong title returns nothing, not something close.** If you request
`Facility Manager` from a nine-person dental practice, there is no such person, and you will get
a miss where `Practice Manager` or a plain owner lookup would have hit. Match the title to the
facility type. If your list mixes facility types heavily, split it into separate jobs by segment
rather than picking one compromise title for all of them.

**`require_website: true` and `has_website: false` together delete your entire run.** The engine
catches this specific contradiction and forces `require_website` back to false with a warning,
but the general lesson stands: a server-side filter that excludes a trait and an enrichment
setting that requires it will burn the scrape and leave you nothing. Both specs here set
`has_website: true` and `require_website: true`, which agree.

**Never set `filters.has_phone: false`.** It excludes every listing that *has* a phone — the
opposite of what the name suggests. The engine strips it and warns, but do not write it.

**The scrape is free; the enrichment is not.** It is tempting to open the facility sweep to
`"limit": "all"` because Maps scraping costs nothing. It does not cost nothing downstream: every
extra lead is an extra enrichment at 3 credits, and `MAX CREDITS` goes unbounded the moment you
combine Find ALL with enrichment. Keep `max_leads` set on this play. It is the only hard budget
stop you have.

---

Related: [../docs/reference/job-spec.md](../docs/reference/job-spec.md) ·
[../docs/how-to/control-costs.md](../docs/how-to/control-costs.md) ·
[../docs/reference/credits.md](../docs/reference/credits.md) ·
[../jobs/examples/05-decision-maker-title.json](../jobs/examples/05-decision-maker-title.json)
