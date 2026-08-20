<div align="center">

<img src="assets/logo.svg" alt="LocalPipe" width="88" height="88">

# LocalPipe GTM Engine

**Describe the lead list you want. Get a CSV with owner names, emails and direct phones.**

Talk to Claude Code in plain English. It handles the Google Maps search, the category
matching, the batching, the rate limits, the pagination, the retries and the enrichment —
then hands you a CSV.

[![Setup: 2 minutes](https://img.shields.io/badge/setup-2%20minutes-BEFA6E)](#quickstart)
[![Dependencies: none](https://img.shields.io/badge/dependencies-none-BEFA6E)](#requirements)
[![Python 3.8+](https://img.shields.io/badge/python-3.8%2B-BEFA6E)](#requirements)
[![Docs](https://img.shields.io/badge/docs-localpipe.io-BEFA6E)](https://www.localpipe.io)

*There is no Apollo for local. Until now.*

</div>

---

## What this is

Apollo and ZoomInfo are built on LinkedIn. Most local business owners aren't on LinkedIn, which
makes those databases close to useless for local outreach. LocalPipe finds the actual owner —
by name, with a personal email and a direct mobile — for plumbers, med spas, dentists, roofers,
gyms and every other local category.

This repo is the **agent-native way to drive it**. You type what you want. Claude Code writes
the job spec, checks the cost, runs it, and reports back.

```
You:     Find me every med spa in the Phoenix metro with 4+ stars.
         I want owner names and emails.

Claude:  Resolved "med spa" → medical spa (Google category, exact match)
         Expanded Phoenix metro → 9 suburbs
         45 keyword × location pairs → 1 API request
         Ceiling: ~2,400 leads, 7,200 credits

         That's above the auto-run threshold. Want me to launch it?

You:     go

Claude:  Running... [8 min later]
         1,847 leads · 1,402 owner names (76%) · 615 owner emails (33%)
         → runs/phoenix-med-spas-20260219-1432/results.csv
```

No JSON. No curl. No thinking about batch sizes.

---

## Quickstart

**1. Get a LocalPipe account and API key** — [sign up here](https://app.localpipe.io/auth?mode=signup),
then open the **API** section of the app and create a key. It starts with `lp_`.

**2. Clone and run setup:**

```bash
git clone https://github.com/dylanbond007/localpipe-api-system.git
cd localpipe-api-system
./scripts/setup.sh
```

It checks your Python, writes `.env`, pastes in your key, and verifies everything works —
including a zero-credit authentication probe. Takes about two minutes.

**3. Open Claude Code in the folder and ask for a list:**

```bash
claude
```

> "Get me 200 plumbers in Austin with websites, owner names and emails"

That's it. Claude reads [`CLAUDE.md`](CLAUDE.md), writes the spec, shows you the cost, runs it,
and gives you the CSV.

**Prefer the CLI?** Everything works standalone:

```bash
python3 engine/lp.py plan jobs/examples/01-austin-plumbers.json   # see cost first
python3 engine/lp.py run  jobs/examples/01-austin-plumbers.json --detach
python3 engine/lp.py status
```

---

## What you can ask for

| You say | What happens |
|---|---|
| "every med spa in the Phoenix metro with 4+ stars" | Metro expands to 9 suburbs, `min_rating: 4.0` |
| "dentists in these 40 zip codes without a website" | `has_website: false` — the web-design play |
| "plumbers, HVAC and electricians across the 10 biggest Texas cities" | 3 categories × 10 cities, one request |
| "restaurants under 3.5 stars with at least 5 reviews" | The reputation-management play |
| "enrich this CSV I exported from Apollo" | Skips the scrape, enriches your rows |
| "unclaimed Google listings for dentists in Denver" | Post-filters on `is_claimed` before spending credits |
| "the practice manager, not the owner" | `decision_maker_title: "Practice Manager"` |

---

## What it handles so you don't have to

The LocalPipe API is asynchronous, paginated, rate-limited and batched. Most integrations get at
least one of those wrong and silently lose data. This engine gets them right:

- **Batches properly.** `query` and `location` are arrays — up to 5 keywords × 25 locations per
  request. 7 keywords across 60 cities is 420 search pairs; a naive loop sends 420 requests, this
  sends **6**. Looping per city is the single most common way integrations drop data.
- **Never times out.** Jobs legitimately run 30+ minutes. The engine polls to terminal status and
  the run survives your shell closing.
- **Retries every 429.** A 429 means the record was *never accepted* — no job, no webhook, no
  trace in your dashboard. Without retry logic a 10k run can silently lose 30–50% of records.
- **Paginates to the end.** Fetches every offset until `has_more` is false.
- **Asserts what it submitted.** Enrich submissions must equal lead count, or it says so loudly
  instead of reporting success.
- **Fails fast on a dead key.** A bad key aborts the whole fleet immediately rather than grinding
  through 10,000 doomed calls.
- **Resumes exactly.** Every phase writes to disk first. Kill it mid-run and `resume` picks up
  where it stopped — **zero duplicate submissions, zero double-billing.**
- **Never writes `"not found"` to your CRM.** The API's literal negative becomes a blank cell.

---

## Real numbers

**Measured by this repo** — 200 Austin plumbers, websites required, one production run:

| | Found | Rate |
|---|---|---|
| Owner names | 148 / 200 | **74%** |
| Verified owner emails | 48 / 200 | 24% |
| Business emails (fallback) | 54 / 200 | 27% |
| **Any email** | 102 / 200 | **51%** |

A separate 10,000-row bulk enrichment sustained ~450 requests/minute with a **100% acceptance
rate and zero 429s.**

**LocalPipe's published platform-wide rates** are 75% owner name, 60% combined email, 20% owner
phone, sub-1% bounce. Our measured owner-name rate landed within a point of that.

Rates vary a lot by vertical. Home services skew toward business emails; professional services
skew toward owner emails. Anyone promising 90% verified owner emails on local businesses is
selling you something.

---

## Playbooks

Ready-to-run plays in [`playbooks/`](playbooks/), each with a job spec, the cost arithmetic, and
the outreach angle:

| Play | Filter | Why it converts |
|---|---|---|
| [No website](playbooks/no-website-rebuild.md) | `has_website: false` | The pitch is self-evident |
| [Reputation rescue](playbooks/reputation-management.md) | `max_rating: 3.5, min_reviews: 5` | Public, undeniable pain |
| [Unclaimed listings](playbooks/unclaimed-listings.md) | `post_filters.is_claimed: false` | "Own this business?" is visible to everyone |
| [Territory mapping](playbooks/territory-mapping.md) | Find-ALL, enrichment off | Cheapest — census first, enrich later |
| [Commercial services B2B](playbooks/commercial-services-b2b.md) | `decision_maker_title` | Categories become your customers |
| [Home-services roll-up](playbooks/home-services-rollup.md) | `min_reviews` + phones | Owner-direct is the whole unlock |

---

## Documentation

| | |
|---|---|
| **[Tutorial: your first list](docs/tutorial/first-list.md)** | Start here — end to end in 10 minutes |
| [How-to: enrich a CSV you already have](docs/how-to/enrich-existing-csv.md) | Skip the scrape |
| [How-to: control costs](docs/how-to/control-costs.md) | Caps, pilots, and the credit gate |
| [How-to: troubleshooting](docs/how-to/troubleshooting.md) | Every error and its fix |
| [Reference: job spec](docs/reference/job-spec.md) | Every field |
| [Reference: CLI](docs/reference/cli.md) | Every command |
| [Reference: credits](docs/reference/credits.md) | What each field costs |
| [Explanation: how the engine works](docs/explanation/architecture.md) | Why it's built this way |
| **[Explanation: compliance & deliverability](docs/explanation/compliance.md)** | **Read before you send anything** |

---

## Cost

Scraping is free on all plans. You pay for enrichment, **only when data is actually found**.

Every run shows a ceiling before it spends anything:

```
MAX CREDITS  600  @ 3 credits/lead — ceiling, not a bill;
             credits are only charged when data is actually found.
```

| Field | Credits |
|---|---:|
| Owner email (verified) | 2 |
| Business email (`info@`) | 1 |
| Owner direct phone | 10 |
| Google Maps search | free |

Claude auto-runs jobs under 1,000 credits and asks first above that.
[Full cost reference](docs/reference/credits.md).

---

## Requirements

- **Python 3.8+** — no `pip install`, no virtualenv, no dependencies. Standard library only.
- **A LocalPipe API key** — [sign up](https://app.localpipe.io/auth?mode=signup), then the **API** section of the app
- **Claude Code** *(optional)* — the CLI works fine on its own, but the plain-English workflow
  is the point. [Install it here](https://claude.com/claude-code).

---

## Before you send

Cold outreach is regulated, and scraped owner emails and mobiles are the most sensitive data in
this pipeline. [`docs/explanation/compliance.md`](docs/explanation/compliance.md) covers CAN-SPAM,
GDPR, PECR, CASL, TCPA and deliverability with sources.

Two rules worth internalizing now:

1. **`business_email` results are unverified** on credit-based plans. Verify them before sending
   or you will burn your domain. `owner_email` results are already verified.
2. **Never send from your primary domain.** Use a separate, warmed sending domain.

You are responsible for complying with the marketing laws in your jurisdiction.

---

<div align="center">

**[localpipe.io](https://www.localpipe.io)** · [Sign up](https://app.localpipe.io/auth?mode=signup) ·
[Dashboard](https://app.localpipe.io/) · [Blog](https://www.localpipe.io/blog) ·
[YouTube](https://www.youtube.com/@LocalPipeGTM)

Questions: [dylan@localpipe.io](mailto:dylan@localpipe.io)

</div>
