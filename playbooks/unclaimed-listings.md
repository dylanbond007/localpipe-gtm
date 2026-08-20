# Unclaimed Google Business Profiles

This play is for local SEO agencies, Google Business Profile consultants, and reputation-management
shops who sell listing claiming, verification, and ongoing profile optimization. You are looking for
businesses whose Google Business Profile still shows the public "Own this business?" prompt — nobody
has verified ownership, so nobody is managing the photos, the categories, the hours, or the reviews.
The pitch is the shortest one in local services: their listing is unmanaged, you can see it from the
outside, and fixing it is a defined piece of work with a defined price.

This is also the play that best explains why `post_filters` exist in this engine at all. Claimed
status is a field the Google Maps scrape **returns** but the API **cannot filter on**. Read the next
two sections carefully before you run anything — getting this wrong costs real credits.

## The signal

An unclaimed profile means no one at the business has completed Google's verification flow. The
practical consequences are visible to any prospect who searches for them: competitors can suggest
edits, the category may be wrong, the hours may be stale, review responses are impossible, and
Google's own interface invites strangers to claim the listing. For a business that gets customers
from local search, that is an open wound.

What makes this a *buying* signal rather than just an interesting fact is that it is unambiguous,
externally verifiable, and time-bound. You are not guessing at intent from a technology install or a
hiring pattern. You are pointing at a specific defect on a specific asset the owner already cares
about, and the fix has a name. It also self-qualifies for budget in the wrong direction — the
businesses least likely to have claimed their profile are often the least sophisticated buyers — 
which is exactly why the niche filter below matters more here than in most plays.

The mechanic that makes this affordable:

| Stage | Cost | Where it happens |
|---|---|---|
| Google Maps scrape (Find ALL) | Free on all plans | LocalPipe API |
| `post_filters.is_claimed: false` | Free | Client-side, in `lp.py`, **after** scrape |
| Enrichment of the survivors | 2–13 credits per lead | LocalPipe API |

Because the scrape is free and enrichment is not, the pattern is: **scrape wide, let `post_filters`
cut it down, then enrich only the survivors.** The engine applies post-filters inside
`phase_enrich_submit`, before a single `/enrich` call is made, so the claimed majority — which will
be most of what you scrape — never costs you anything.

### The trap, stated plainly

`is_claimed` is **not** a server-side filter. It is not in `VALID_FILTERS`. If you write this:

```jsonc
"filters": { "is_claimed": false }     // WRONG — does nothing
```

the engine strips the key and prints a warning in the plan block:

```
    ! 'is_claimed' is not a server-side filter and was dropped — use post_filters.is_claimed instead
```

If you skip reading the plan output, what actually runs is an **unfiltered** scrape followed by
enrichment of every claimed business in the metro. The scrape is still free; the enrichment is not.
On a 2,000-lead metro sweep at 3 credits per lead, that mistake is 6,000 credits for a list where
roughly nothing matches your pitch.

The correct placement is a sibling of `search`, not a child of it:

```jsonc
"post_filters": { "is_claimed": false }   // RIGHT — client-side, pre-enrichment
```

## The job spec

Save as `jobs/unclaimed-tucson.json`. Four higher-ticket categories across the Tucson metro, Find
ALL mode, claimed listings discarded before anyone pays for them.

```json
{
  "name": "unclaimed-tucson",
  "search": {
    "queries": ["dentist", "law firm", "hvac contractor", "medical spa"],
    "locations": [
      "Tucson, AZ",
      "Oro Valley, AZ",
      "Marana, AZ",
      "Sahuarita, AZ",
      "Green Valley, AZ",
      "Vail, AZ"
    ],
    "limit": "all",
    "filters": { "min_reviews": 3 },
    "relevance_filter": "off",
    "resolve_categories": true
  },
  "post_filters": {
    "is_claimed": false,
    "exclude_name_contains": ["Aspen Dental", "SmileDirect", "Comfort Dental", "One Hour"]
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

Field-by-field, the choices that are not obvious:

| Field | Why |
|---|---|
| `"limit": "all"` | The scrape is free and unclaimed listings are a minority of any metro. Capping the scrape caps the wrong stage — you would be throwing away free rows before the filter that matters runs. |
| `filters.min_reviews: 3` | Server-side and free. A profile with a handful of reviews has customers; a zero-review unclaimed listing is frequently defunct, duplicate, or auto-generated. Drop this to `1` or remove it if your survivor count comes back too thin. |
| No `has_website` filter | Unclaimed businesses often have no site. Filtering either direction here cuts real prospects. See the enrichment tradeoff under [What to expect](#what-to-expect). |
| `post_filters.exclude_name_contains` | Chain and franchise locations are usually managed by a corporate account; even when a specific location scrapes as unclaimed, the local manager cannot buy from you. Replace this list with the chains that dominate your own market. |
| `enrich.require_website: false` | Leads with no website still enrich by business name plus location. Setting this `true` raises your hit rate and shrinks your list — a deliberate trade, not a free win. |
| `enrich.max_leads: 300` | The hard budget cap that turns an unbounded Find ALL into a number you can approve. See below. |

The four categories resolve cleanly against the taxonomy — `dentist`, `law firm`,
`hvac contractor`, and `medical spa` are all exact matches at confidence 1.0, so the plan block will
show no `! low confidence` warnings. Confirm before you edit them:

```bash
python3 engine/categories.py resolve "dentist" "law firm" "hvac contractor" "medical spa"
```

## The ceiling

The batching arithmetic first, because it is the part people get wrong:

```
4 keywords × 6 locations   = 24 keyword×location pairs
                           → 1 /maps-search request
```

Not 24 requests. `query` and `location` are arrays, capped at 5 keywords and 25 locations per
request, so 24 pairs fit in a single call. The same four keywords across 25 cities — 100 pairs —
would also be one request. You do not loop.

Now the credits. `limit: "all"` means the scrape is genuinely unbounded, so the only thing standing
between you and an open-ended bill is `enrich.max_leads`. With `want_email` (2) plus
`want_general_email` (1), this spec bills at 3 credits per lead:

```
300 leads (enrich.max_leads) × 3 credits/lead = 900 credits maximum
```

The plan block will read `MAX LEADS unbounded` and `MAX CREDITS 900` at the same time. That is not a
contradiction: the scrape is uncapped and free, and the cap applies to the paid stage.

**900 credits is under 1,000, so this one launches without asking.** Anything above 1,000 credits,
or any Find ALL spec with `max_leads: null`, needs an explicit yes from whoever owns the budget
before you run it. Three ways this spec crosses that line:

| Change | Credits/lead | Ceiling | Approval |
|---|---:|---:|---|
| As written above | 3 | 900 | No — just run it |
| `max_leads: 1000` (full metro coverage) | 3 | 3,000 | Yes |
| `want_phone: true` added | 13 | 3,900 | Yes |
| `max_leads: null` | 3 | unbounded | Yes, always |

Two honest caveats on that ceiling. First, it is a **ceiling, not a bill** — credits are charged only
when data is actually found, and on a segment with thin web presence a meaningful share of leads
return nothing. Second, and specific to this play: **the plan block computes the ceiling before the
scrape runs, so it cannot account for `post_filters`.** The engine has no idea yet how many listings
will come back unclaimed. Your actual enriched count is whatever survives the filter, capped at
`max_leads`, and it will normally be far below the printed ceiling. The number to watch is the
survivor line in `run.log`:

```
  post_filter is_claimed=False: 214 of 1863 kept
  post_filters: 1863 -> 198 leads (1665 excluded before spending any credits)
```

The rates behind this arithmetic are the engine's configured ceiling values, and LocalPipe's own
credits are spent only on a successful find — see [../docs/reference/credits.md](../docs/reference/credits.md)
for the full table and how to override them for your plan.

## Running it

```bash
# 1. Confirm setup. Zero credits.
python3 engine/lp.py doctor

# 2. Plan it and READ the output. Check three things: no '! low confidence' category
#    warnings, POST-FILTERS shows is_claimed, and no '! ... was dropped' warning.
python3 engine/lp.py plan jobs/unclaimed-tucson.json

# 3. Launch detached. Returns instantly; the run outlives your shell.
python3 engine/lp.py run jobs/unclaimed-tucson.json --detach

# 4. Poll until you see [DONE] or [FAILED]. Every 30-60s. Runs take 5-30+ minutes.
python3 engine/lp.py status

# 5. Hit rates and send-readiness.
python3 scripts/preview_csv.py runs/unclaimed-tucson-<stamp>/results.csv
```

If your key lives in `~/.zshrc` rather than `./.env`, prefix the `run` command — a detached run
inherits the key from the shell that launched it, so only that one command needs it:

```bash
eval "$(grep -h '^export LOCALPIPE_API_KEY=' ~/.zshrc | tail -1)" && \
  python3 engine/lp.py run jobs/unclaimed-tucson.json --detach
```

### The safer two-phase variant

Because the scrape is free, you can look at the unclaimed population before committing a single
credit. Run phase one with enrichment off:

```json
{
  "name": "unclaimed-tucson-census",
  "search": {
    "queries": ["dentist", "law firm", "hvac contractor", "medical spa"],
    "locations": ["Tucson, AZ", "Oro Valley, AZ", "Marana, AZ", "Sahuarita, AZ", "Green Valley, AZ", "Vail, AZ"],
    "limit": "all",
    "filters": { "min_reviews": 3 }
  },
  "dedupe": true,
  "enrich": { "enabled": false }
}
```

That produces a `results.csv` with an `is_claimed` column and costs nothing. Count the unclaimed rows,
eyeball a few against Google Maps in a browser, and only then enrich — by feeding that same CSV back
in as a source, with the post-filter applied at that stage:

```json
{
  "name": "unclaimed-tucson-enrich",
  "source": { "csv": "./runs/unclaimed-tucson-census-<stamp>/results.csv" },
  "post_filters": { "is_claimed": false },
  "dedupe": true,
  "enrich": {
    "enabled": true,
    "want_email": true,
    "want_general_email": true,
    "general_email_fallback_only": true,
    "max_leads": 300
  }
}
```

CSV mode auto-maps the `is_claimed` column back to the same internal field, and `post_filters` apply
identically. This costs one extra step and buys you certainty about what you are about to pay for.

## What to expect

**We have not run this exact play end to end.** The honest position is that the mechanics are
verified and the yield is not, so here is what is measured, what is vendor-published, and what is
inference.

Measured, on this engine, in one real production run: 200 Austin plumbers with `has_website: true`
returned 200 leads, 148 owner names (74%), 48 verified owner emails (24%), 54 business emails (27%),
and 102 leads with at least one email (51%). Runtime was about 27 minutes, of which roughly 14 was
the Maps scrape itself. That is your reference point for a *website-having, claimed-majority*
segment.

Vendor-published, not independently measured: LocalPipe reports platform-wide rates of 75% owner
name, 60% combined email, 20% owner phone, and a sub-1% bounce rate. Treat those as the vendor's
figures, not as a forecast for this segment.

Inference, stated as inference: unclaimed listings correlate with thinner digital presence — fewer
websites, less Secretary of State and BBB surface area, weaker social profiles — and enrichment
draws on exactly those sources. **Expect owner email hit rates below the plumber benchmark, not
above it.** How far below, we do not know. Run the 300-lead capped version first and measure your
own number before scaling to a full metro.

What varies most, in rough order of impact:

- **Niche.** Dental and legal maintain more web presence than, say, landscaping, and enrich better.
- **`require_website`.** Setting it `true` will raise your hit rate and cut your list size. Whether
  that trade is worth it depends on whether you would actually email a no-website prospect.
- **Metro density.** Dense metros yield more listings but a lower unclaimed rate; rural and exurban
  areas invert both.
- **Unclaimed share itself.** We have no measured figure for what fraction of a typical metro
  scrapes as unclaimed. The `post_filter is_claimed=False` line in `run.log` gives you yours on the
  first run — write it down, it is the number that makes every future ceiling estimate real.

Use `business_email` with care. On credit-based plans it is **unverified**, unlike `owner_email`.
Send to it only if you accept the bounce risk on your sending domain.

## The outreach angle

This segment responds because the observation is specific and checkable. You are not opening with a
generic audit offer; you are naming a defect the recipient can confirm in fifteen seconds on their
own phone, and which their customers can see too.

Agencies who publish results for this play report a specific subject line that leans entirely on that
verifiability, quoted verbatim as they wrote it:

> `[Business Name]'s Google listing says "Own this business?"`

Those same agency-published accounts cite a **6–8% reply rate on a pre-filtered list** and deal sizes
of **$300–600 one-time** for claiming and optimization, with **$150–300/month** for ongoing profile
management. These are practitioner-published figures from third parties. We have not measured them,
they are not LocalPipe data, and they describe outcomes on lists whose composition and sending
practices we cannot see. Treat them as directional evidence that the play works for someone, not as
a forecast for your list.

The body writes itself from the fields you already have. Name the business, name the defect, name
the consequence, and offer the fix as a fixed-scope job rather than a retainer — the retainer is the
second conversation. The `owner_first_name` field is what makes this land as a person noticing a
problem instead of a blast, so it is worth prioritizing rows where `owner_email` and
`owner_first_name` are both populated for the first send, and treating `business_email`-only rows as
a second wave.

**Prioritize higher-ticket niches.** Dental, legal, HVAC, and med spa carry a customer lifetime value
that makes a $500 claiming engagement and a $200/month retainer trivially justifiable, and they are
more likely to already be buying marketing services. The same list logic applied to nail salons and
food trucks produces a longer list of prospects who will haggle over $300. That is why the spec above
leads with four categories rather than sweeping every business type in the metro.

## Watch out for

**`filters.is_claimed` silently does nothing.** This is the big one, covered above. It is dropped
from the request with a warning; if you do not read the plan block, you run an unfiltered scrape and
enrich the claimed majority at full price. Always confirm the plan block shows a `POST-FILTERS` line
containing `is_claimed`.

**A missing `is_claimed` field reads as unclaimed.** The engine's filter coerces the value with
`bool()`, so a lead where the field is absent or empty evaluates to `False` and is **kept** by
`is_claimed: false`. If the scrape did not populate that field for some rows, those rows will sail
through the filter and get enriched. Check the field is actually present and populated before you
trust the cut:

```bash
python3 -c "
import json, sys, collections
c = collections.Counter()
for line in open(sys.argv[1]):
    c[repr(json.loads(line).get('is_claimed'))] += 1
print(c.most_common())
" runs/unclaimed-tucson-<stamp>/leads.jsonl
```

If you see a large `None` or `''` bucket, your survivor count is inflated and you are paying to
enrich rows whose status you never actually learned.

**These lists decay, and they decay in the direction that hurts.** Claimed status changes over time —
that is the whole point of your pitch, and every competitor's. The moment a business claims its
profile, the "Own this business?" prompt disappears from the public listing, which means your subject
line becomes verifiably false to the one person best positioned to check it. There is no way to
refresh claimed status short of re-scraping, and we have no measured decay rate to quote. Treat the
scrape date as an expiry date: **re-run the job before each campaign rather than reusing a list**,
and spot-check a sample of listings in a browser immediately before you send. The scrape is free, so
the only cost of re-running is the enrichment of newly-appeared unclaimed listings.

**The `max_leads` cap truncates in scrape order, not in quality order.** `enrich.max_leads: 300`
takes the first 300 survivors off disk — it is not selecting your best 300. If you cap, you are
cutting arbitrarily. Either accept that for a pilot, or tighten `min_reviews` and your category list
until the natural survivor count lands near your budget. The engine logs the truncation loudly:
`ENRICH ! CAPPED at 300 of 512 leads by enrich.max_leads`.

**Unclaimed sets contain more junk than claimed sets.** Duplicate pins, closed businesses, and
auto-generated listings all skew unclaimed, because nobody is there to clean them up. `min_reviews`
is your cheapest defense; `post_filters.exclude_name_contains` handles the chains; and a manual
eyeball of twenty rows before you send handles the rest.

**Verify before you pitch, and be precise about what you are offering.** You are offering to claim
and manage the profile on the owner's behalf with their authorization — claiming a listing you do
not own or have permission to manage violates Google's terms and will eventually cost you the
account you did it from. Check the actual live listing for a sample before sending, both because the
data may have aged and because being wrong in the first line of a cold email is unrecoverable.
General sending obligations — CAN-SPAM, GDPR, suppression — are in
[../docs/explanation/compliance.md](../docs/explanation/compliance.md).

---

Related: [job spec reference](../docs/reference/job-spec.md) ·
[credits and cost](../docs/reference/credits.md) ·
[controlling costs](../docs/how-to/control-costs.md) ·
[enriching an existing CSV](../docs/how-to/enrich-existing-csv.md) ·
[troubleshooting](../docs/how-to/troubleshooting.md)
