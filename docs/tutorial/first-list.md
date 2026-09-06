# Tutorial: your first list

You are going to build a real lead list: 200 plumbers in Austin, Texas, with owner names and
email addresses, delivered as a CSV you can open in a spreadsheet.

Everything here is already in the repo. You will not write any JSON, edit any code, or make a
single decision about batching or rate limits. You will run six commands and read their output.

**About the time.** This takes roughly ten minutes of your attention. The run itself takes
longer — the one verified production run of this exact job took about 27 minutes end to end,
and you do not have to sit and watch it. We will get to why it takes that long, and why that is
a good sign rather than a bad one.

**What it costs.** The Google Maps scrape is free on every plan. Enrichment is what you pay for,
and only when data is actually found. This job's ceiling is 600 credits. The real charge is
lower, because you are not charged for the leads where no owner email exists.

If anything in here doesn't match what you see on your screen, that is worth knowing about —
[docs/how-to/troubleshooting.md](../how-to/troubleshooting.md) covers every error the engine can
produce, and you can email dylan@localpipe.io.

---

## Before you start

You need three things:

| | |
|---|---|
| Python 3.8 or newer | Already on macOS and most Linux systems. There is nothing to `pip install` — the engine is standard library only. |
| A LocalPipe API key | [Sign up](https://app.localpipe.io/auth?mode=signup), then the API section of the app. It starts with `lp_`. |
| This repo, cloned | `git clone`, then `cd` into it. |

Run every command in this tutorial from the repo root — the folder that contains `engine/`,
`jobs/` and `scripts/`.

---

## Step 1 — Run setup

```bash
./scripts/setup.sh
```

This does four things: finds a Python 3.8+ interpreter, creates `.env` from `.env.example`,
prompts you to paste your API key, and then runs the doctor to prove the whole chain works.

When it asks for your key, paste it and press Enter. The script writes it to `.env`, which is
gitignored and `chmod 600`. Your key never leaves your machine and never gets committed.

If you already have the key in your environment, you can skip the prompt entirely:

```bash
LOCALPIPE_API_KEY=lp_your_key_here ./scripts/setup.sh
```

Missed the prompt or pasted the wrong thing? Open `.env`, fix the `LOCALPIPE_API_KEY=` line, and
run the script again. It is safe to run as many times as you like.

---

## Step 2 — Confirm everything works

Setup runs this for you at the end, but run it yourself once so you know the command exists:

```bash
python3 engine/lp.py doctor
```

```
LocalPipe GTM Engine — doctor

  OK python       3.13.3
  OK taxonomy     4,285 categories · data/categories.csv
  OK api key      ...9f4c (35 chars, from .env) — OK
  OK tls          verified via certifi bundle
  OK api reach    HTTP 404 · https://uunrlffonnvmbsstkpze.supabase.co/functions/v1
  OK key valid    authenticated (zero-cost probe — no credits used)

  All checks passed. Try your first list:

    python3 engine/lp.py plan jobs/examples/01-austin-plumbers.json
```

Six lines, and two of them deserve a word of explanation because they look alarming and aren't.

**`api reach    HTTP 404`** is the correct, healthy answer. The engine asks the API about a
deliberately fake task ID. A 404 proves the request reached the real server and got a real
answer. What you do not want to see there is a transport error, which means DNS, a firewall or a
VPN is in the way.

**`key valid`** is a genuine authenticated call, not a guess. The engine asks the API to cancel
an enrichment job that does not exist. That call requires a valid key, and it cannot possibly
spend a credit. `doctor` costs you nothing, every time you run it.

**`taxonomy 4,285 categories`** is Google's own place-category list, vendored into the repo at
`data/categories.csv`. That is what turns the words you type into the category Google actually
indexes on.

If any line comes back `XX` instead of `OK`, the doctor prints the specific fix underneath and
exits non-zero. Fix that before continuing — every later step depends on it.

---

## Step 3 — Look at the job spec

A **job spec** is a small JSON file describing the list you want. The repo ships with five
examples. Open the first one:

```bash
cat jobs/examples/01-austin-plumbers.json
```

```json
{
  "name": "austin-plumbers",
  "_comment": "The 5-minute starter. One city, 200 leads, owner email with info@ fallback. 600 credit ceiling.",
  "search": {
    "queries": ["plumbers"],
    "locations": ["Austin, TX"],
    "limit": 200,
    "filters": { "has_website": true }
  },
  "dedupe": true,
  "enrich": {
    "enabled": true,
    "want_email": true,
    "want_phone": false,
    "want_general_email": true,
    "general_email_fallback_only": true,
    "max_leads": 200
  }
}
```

Here is every field, in the order it appears.

**`name`** names the run. It becomes the folder your results land in, so keep it short and
kebab-case. This run will write to `runs/austin-plumbers-<timestamp>/`.

**`_comment`** is a note to yourself. The engine reads a fixed set of top-level keys and ignores
everything else, so you can annotate your specs freely.

**`search.queries`** is what you're looking for, in plain English. It is an **array** — you could
write `["plumbers", "hvac contractor", "electrician"]` and all three would be searched in the
same request. By default the engine resolves each phrase to a real Google category before
searching. You can see exactly what it will do:

```bash
python3 engine/categories.py resolve "plumbers"
```

```
OK 'plumbers'                   -> 'plumber' (0.97)
```

A 0.97 match is as good as it gets. Searching Google's real `plumber` category returns plumbers;
searching the literal string "plumbers" returns whatever Google's fuzzy text matching feels like
that day, which is how lists end up full of hardware stores.

**`search.locations`** is where. Also an array. It accepts `"Austin, TX"`, a bare ZIP like
`"78704"`, a state, or a country. When you use a ZIP you can add `radius_km` to the filters (5 to
80, default 25); radius does nothing for a named city.

**`search.limit`** is a total cap per `/maps-search` task, shared across its pairs — not per
pair. One keyword and one city here means 200 means 200. Across several keywords with an integer
limit the engine sends one request per keyword, so the ceiling is `requests × limit`: five
keywords at `"limit": 300` is 5 × 300 = 1,500, and the ten cities share each keyword's 300.
Setting `"limit": "all"` turns on Find ALL mode, which pulls every matching listing with no cap
— powerful, and not what you want on your first run.

**`search.filters`** are applied by the API, server-side, *before* results come back. That makes
them free: a lead excluded by a filter never reaches you and never costs an enrichment credit.
`has_website: true` here means every lead has a website, which matters because a website is the
richest signal the enrichment step has to work with. The other server-side filters are
`min_rating`, `max_rating`, `min_reviews`, `max_reviews`, `has_phone`, `price_level`,
`opens_before`, `closes_after` and `radius_km`. Anything else you put in this block is not a real
filter, and the engine will tell you so loudly rather than silently running an unfiltered scrape
you didn't ask for and did pay to enrich.

**`dedupe`** collapses the same business appearing under two keywords or in two overlapping
cities. Leave it on.

**`enrich.enabled`** turns on the contact-finding half of the pipeline. Set it to `false` and you
get a free census of businesses — names, addresses, ratings, websites — with no owner data and no
credits spent. That is a real strategy, covered in
[playbooks/territory-mapping.md](../../playbooks/territory-mapping.md).

**`enrich.want_email`** asks for the owner's personal email. **2 credits.** These come back
verified.

**`enrich.want_phone`** asks for the owner's direct phone. **10 credits.** It is off here. Turn it
on deliberately, not by habit — it is five times the cost of an email.

**`enrich.want_general_email`** asks for the business's public email, the `info@` or
`contact@` address. **1 credit.** It comes back as the field `business_email`, and on
credit-based plans it is **not verified**. Treat it as a lead, not as a send-ready address.

**`enrich.general_email_fallback_only`** means the business email is only attempted when no owner
email was found. You get one email per business rather than paying for both.

**`enrich.max_leads`** is a hard budget cap. If the scrape somehow returns more than 200 leads,
enrichment stops at 200 and the log says so in capital letters rather than quietly overspending.

Every field, including the ones this example leaves at their defaults, is documented in
[docs/reference/job-spec.md](../reference/job-spec.md).

---

## Step 4 — Plan it

Never run a job you haven't planned. `plan` touches the API not at all, spends nothing, and tells
you what is about to happen.

```bash
python3 engine/lp.py plan jobs/examples/01-austin-plumbers.json
```

```
  JOB          austin-plumbers
  CATEGORIES   ['plumber']
  LOCATIONS    1 — Austin, TX
  FILTERS      {'has_website': True}
  BATCHING     1 keyword x location pairs -> 1 /maps-search request(s)
  LIMIT        200 per request (shared task cap across its pairs)
  MAX LEADS    200
  ENRICH       email, general_email | target: owner | cap 200 leads
  MAX CREDITS  600
               @ 3 credits/lead — ceiling, not a bill;
               credits are only charged when data is actually found.
```

Line by line:

**`JOB`** — the run name, from the spec.

**`CATEGORIES`** — the Google categories that will actually be searched, after resolution. Your
word was "plumbers"; what gets searched is `plumber`. This is the single most important line in
the block. If a category resolves badly, the entire run scrapes the wrong thing and every credit
is wasted. When confidence is below 0.90 the engine prints an extra line beneath it:

```
    ! low confidence: 'consulting' -> 'consultant' (confidence 0.72); alternatives: [...]
```

If you ever see `! low confidence`, stop and check the alternatives with
`python3 engine/categories.py resolve "your term"` before running. You will not see it here.

**`LOCATIONS`** — how many places, and the first eight of them by name.

**`FILTERS`** — the server-side filters that survived validation. If you had typed something that
isn't a real filter, a `!` warning line would appear here naming the key that got dropped and,
where one exists, the client-side equivalent to use instead.

**`BATCHING`** — the heart of the engine. `query` and `location` are arrays, and the API accepts
up to 5 keywords × 25 locations in a single request. Here 1 pair becomes 1 request, which is
unremarkable. The point shows up at scale: 7 keywords across 60 cities is 420 pairs, and this
line would read `-> 6 /maps-search request(s)`. Loops send 420. Loops also get rate limited, and
a rate-limited request is a silently dropped record.

**`LIMIT`** — the per-task cap, restating the number from the spec.

**`MAX LEADS`** — pairs × limit. Under Find ALL mode this reads `unbounded`, which is your cue to
think before launching.

**`ENRICH`** — which fields are being requested, whether you're targeting the owner or a named
job title, and any lead cap.

**`MAX CREDITS`** — read this one carefully, because it is the number most likely to scare you
unnecessarily.

600 is a **ceiling, not a bill.** The arithmetic is 200 leads × 3 credits per lead, where 3 is 2
for the owner email plus 1 for the business email. It assumes the worst case in three separate
ways at once: that the scrape returns the full 200, that every single one gets an owner email,
*and* that every single one also falls through to a business email. Those last two cannot both be
true for the same lead — `general_email_fallback_only` guarantees it. The ceiling is deliberately
pessimistic, because a cost estimate that undershoots is worse than useless.

What you are actually charged is driven by what is found. On the verified run of this job, 48
owner emails and 54 business emails were found, so the real spend was nowhere near 600.

The engine also uses the **highest** published figure for each credit cost whenever LocalPipe's
published rates, assuming every field is found on every lead — the same pessimism, applied to the
per-field rates. [docs/reference/credits.md](../reference/credits.md) shows the full table and
where the numbers came from.

**The threshold to remember:** under 1,000 credits is a small, safe run. Above that, or unbounded,
is worth a second look before you launch. [docs/how-to/control-costs.md](../how-to/control-costs.md)
covers pilots, caps and how to size a big sweep before committing to it.

---

## Step 5 — Run it

```bash
python3 engine/lp.py run jobs/examples/01-austin-plumbers.json --detach
```

```
[10:12:04] START   austin-plumbers  (1 search request(s), 1 pairs, limit=200/pair)
detached pid=48213
run_dir=/path/to/localpipe-gtm/runs/austin-plumbers-20260819-101204
watch: python3 engine/lp.py status runs/austin-plumbers-20260819-101204
```

That returns in about a second. The work is now running in a detached background process that
owns the whole chain — search, poll, paginate, enrich, poll again, write CSV.

`--detach` is not a convenience flag, it is the design. These jobs run for tens of minutes.
A detached run survives you closing the terminal, losing your SSH session, or shutting the lid.
Everything it does is written to disk before it moves on, so there is no in-memory state to lose.

You can now walk away. Nothing you do — short of `cancel` — will interrupt it.

---

## Step 6 — Watch it work

```bash
python3 engine/lp.py status
```

With no arguments, `status` reports on the newest run. Pass a run directory to check a specific
one. It is a cheap local read of a state file and a log tail; run it as often as you like.

A minute in, you will see something like this:

```
run      runs/austin-plumbers-20260819-101204
phase    scrape_poll  [running]
scrape   0/1 task(s) collected

--- last 12 log lines ---
[10:12:04] START   austin-plumbers  (1 search request(s), 1 pairs, limit=200/pair)
[10:12:05] SEARCH  submitting 1 batched /maps-search request(s) (1 keyword x location pairs)
[10:12:06]   task 7f3c...  <- 1 kw x 1 loc
[10:12:06] POLL    1 scrape task(s); 0 lead(s) already on disk
[10:12:21]   task 7f3c...: processing 3/42 units, 0 leads
```

### The five phases, and why each takes as long as it does

**`search`** — seconds. The engine submits the batched `/maps-search` request and gets back a
task ID. That is all this phase does.

**`scrape_poll`** — **the long one.** On the verified Austin run this took about 14 of the 27
total minutes. Google Maps scraping happens on LocalPipe's infrastructure, in a fair-share queue,
and it genuinely takes that long to walk a category across a city and pull complete listings. The
engine polls every 15 seconds and logs progress as work units complete. When the task finishes,
the engine pages through every offset until there is nothing left — a partial scrape is worse
than no scrape, so it never stops early.

If a task sits still for more than 20 minutes, the engine logs a note saying so and **keeps
waiting**. That is correct behavior, not a hang. These jobs never expire server-side, so there is
no deadline to race and no reason to give up on one.

**`enrich_submit`** — a minute or so for 200 leads. One `/enrich` call per lead, eight at a time,
globally throttled to stay under the API's rate limit. Watch for this line at the end:

```
[10:27:41] ENRICH  count assertion OK — 200 submissions == 200 leads
```

That is the engine proving to itself that it didn't drop anything. If it ever prints
`!! COUNT MISMATCH` instead, the run is incomplete — `resume` it, and don't treat the CSV as
final. That assertion exists because submitting fewer enrichment calls than you have leads is
data loss that otherwise looks exactly like success.

**`enrich_poll`** — the other long stretch. Each enrichment job runs independently on LocalPipe's
side, working across the business's website, Facebook, Instagram, BBB and Secretary of State
filings to find the actual human who owns the business. The engine polls all of them in parallel
every few seconds and logs a running count:

```
[10:31:12]   enriched 84/200  (116 pending)
```

That counter is the one to watch. It only moves forward.

**`output`** — instant. Merges scrape data and enrichment data into `results.csv`, writes the
final stats, and drops a `DONE` file in the run directory.

### Knowing when it's finished

Keep running `status` every 30 to 60 seconds. You are waiting for `[DONE]`:

```
run      runs/austin-plumbers-20260819-101204
phase    done  [DONE]
scrape   1/1 task(s) collected
leads    200
enrich   200/200 complete (target 200)
stats    {"leads": 200, "enriched": 200, "owner_name_found": 148, "owner_email_found": 48, "owner_phone_found": 0, "business_email_found": 54}

--- last 12 log lines ---
[10:38:52] OUTPUT  /path/to/runs/austin-plumbers-20260819-101204/results.csv
[10:38:52] RESULT  200 leads | 148 owner names | 48 owner emails | 0 phones | 54 business emails
[10:38:52] ERRORS  none — no 429s, no 5xx, no rejected submissions
[10:38:52] DONE
```

The other terminal state is `[FAILED]`, which prints the reason on an `error` line and in the
log. Whatever caused it, `python3 engine/lp.py resume runs/<run> --detach` picks up from the last
completed phase and re-submits nothing that already went through — so a failure never costs you
credits twice. [docs/how-to/troubleshooting.md](../how-to/troubleshooting.md) maps every failure
to its fix.

If you need to stop a run early, `python3 engine/lp.py cancel runs/<run>` cancels the in-flight
work server-side and preserves everything already collected. You can still get a CSV out of a
cancelled run with `python3 engine/lp.py csv runs/<run>`.

---

## Step 7 — Read the results before you open them

```bash
python3 scripts/preview_csv.py runs/austin-plumbers-20260819-101204/results.csv
```

This is the fastest way to judge a list. Here are the real numbers from the verified run,
abridged to the rows worth discussing:

```
  results.csv  —  200 rows

  COVERAGE
    owner_name       █████████████████████·······    148  74.0%
    owner_email      ███████·····················     48  24.0%
    owner_phone      ····························      0   0.0%
    business_email   ████████····················     54  27.0%
    website          ████████████████████████████    200 100.0%

  SEND-READINESS
    verified owner email       48  24.0%   send now
    business email only        54  27.0%   VERIFY FIRST — unverified on credit plans
    no email                   98  49.0%   phone or skip

  OK  no 'not found' strings — safe to import
```

Your own output will also print `phone` and `rating` coverage rows, and a sample of matched
owners at the bottom. I've left the `phone` and `rating` figures out here rather than quote
numbers that weren't measured — those two columns come from the Google Maps listing rather than
from enrichment, so they cost nothing and are unrelated to how well enrichment performed.

**How to read this.** `owner_name` at 74% is the headline: for three of every four businesses,
you now know who runs it, which changes the first line of a cold email whether or not you have
their address. `owner_email` at 24% is verified and send-ready today. `business_email` at 27% is
the `info@` fallback, and it is **not verified on credit-based plans** — send to those without
verifying first and you will damage your sending domain. `owner_phone` is zero because this job
had `want_phone: false`, exactly as specified.

**Your numbers will be different, and that is normal.** Hit rates vary substantially by vertical
and by geography. Home services like plumbing skew toward business emails; professional services
skew toward owner emails. Dense metros generally outperform rural areas. LocalPipe reports
platform-wide rates of 75% owner name, 60% combined email and 20% owner phone; the measured
owner-name rate on this run landed within a point of that, while the email rate came in below the
platform-wide figure. Both outcomes are ordinary. Treat the numbers above as one honest data
point from one vertical in one city, not as a promise.

The `no 'not found' strings` line is a tripwire. The API returns the literal text `not found` for
a negative result, and the engine converts it to an empty cell. That check confirms none leaked
through, so the file is safe to import into a CRM.

---

## Step 8 — Open the CSV

```bash
open runs/austin-plumbers-20260819-101204/results.csv     # macOS
```

One row per business, 24 columns, in three groups.

**From the Google Maps listing** — free, always present:

| Column | What it is |
|---|---|
| `business_name` | The listing name |
| `website`, `phone` | The business's public contact points, not the owner's |
| `full_address`, `city` | Location |
| `rating`, `review_count` | Reputation signals — useful for prioritizing outreach |
| `matched_category` | The Google category this listing matched |
| `types` | All categories Google assigns it, comma-joined |
| `price_level`, `is_claimed` | Price tier; whether the owner has claimed the profile |
| `place_id`, `latitude`, `longitude` | Google's stable ID and coordinates |

**From enrichment** — what your credits bought:

| Column | What it is |
|---|---|
| `owner_name`, `owner_first_name`, `owner_last_name` | The human who runs the business. Use the first name in your opener. |
| `owner_email` | Personal email. **Verified.** |
| `owner_phone` | Direct line. Blank on this run — `want_phone` was off. |
| `business_email` | The `info@` fallback. **Unverified on credit plans.** |
| `email_provider` | The mail host behind the address |
| `owner_role` | Their stated role — Owner, President, Managing Partner |
| `decision_maker_title` | Populated when you targeted a specific title instead of the owner |

**From the engine:**

| Column | What it is |
|---|---|
| `enriched` | `yes` or `no` — whether this lead came back from enrichment at all |

Empty cells mean "not found," honestly. They are never the string `"not found"`, never `NULL`,
never a placeholder. Sort by `owner_email` to put your send-ready rows at the top, and sort the
remainder by `review_count` to prioritize by business size.

---

## The same thing, in one sentence

Everything above is the manual path, and it is worth doing once so you know what the machine is
actually doing on your behalf. In normal use you open Claude Code in this folder and type:

> "Get me 200 plumbers in Austin with websites, owner names and emails."

Claude writes the job spec, runs `plan`, shows you the credit ceiling, launches the run detached,
polls it to completion, and hands you the CSV with the hit rates — following the protocol in
[CLAUDE.md](../../CLAUDE.md). It will auto-run anything under 1,000 credits and ask you first
above that.

---

## Before you send anything

You now have real people's names and email addresses. Two rules, both non-negotiable:

1. **`owner_email` is verified. `business_email` is not**, on credit-based plans. Run the
   business emails through a verification service before sending, or you will burn your domain
   reputation on bounces.
2. **Never send from your primary domain.** Use a separate, warmed sending domain so a bad
   campaign cannot take down your real email.

Cold outreach is regulated — CAN-SPAM, GDPR, PECR, CASL and TCPA all potentially apply depending
on where you and your prospects are.
[docs/explanation/compliance.md](../explanation/compliance.md) covers them with sources. Read it
before your first send, not after.

---

## What to try next

Now that a full run has worked once, the interesting question is which list is worth building.

**Run a real play.** The [`playbooks/`](../../playbooks/) directory has six vertical GTM plays,
each with a ready-to-run job spec, the credit arithmetic, and the outreach angle that makes it
convert:

| Play | The idea |
|---|---|
| [No website](../../playbooks/no-website-rebuild.md) | `has_website: false` — the pitch writes itself |
| [Reputation rescue](../../playbooks/reputation-management.md) | Low rating, enough reviews to prove it's real |
| [Unclaimed listings](../../playbooks/unclaimed-listings.md) | Filter on `is_claimed` before spending a credit |
| [Territory mapping](../../playbooks/territory-mapping.md) | Enrichment off — a free census, enrich later |
| [Commercial services B2B](../../playbooks/commercial-services-b2b.md) | Target a job title instead of the owner |
| [Home-services roll-up](../../playbooks/home-services-rollup.md) | Owner-direct phones as the whole unlock |

**Enrich a list you already have.** If you have a CSV of businesses from anywhere — an Apollo
export, a scraped directory, a conference attendee list — you can skip the scrape entirely and
just run enrichment against it. See
[docs/how-to/enrich-existing-csv.md](../how-to/enrich-existing-csv.md).

**Scale up without overspending.** Going from one city to twenty-five changes the credit
arithmetic considerably. [docs/how-to/control-costs.md](../how-to/control-costs.md) covers
pilot runs, `max_leads` caps, and how to size a sweep before you commit to it.

**Understand why it's built this way.** If you want to know what the engine is protecting you
from — the batching, the 429 retries, the pagination, the resumability —
[docs/explanation/architecture.md](../explanation/architecture.md) explains the reasoning behind
each one.

**Reference, when you need a specific answer:**
[job spec fields](../reference/job-spec.md) ·
[every CLI command](../reference/cli.md) ·
[what each field costs](../reference/credits.md) ·
[troubleshooting](../how-to/troubleshooting.md)
