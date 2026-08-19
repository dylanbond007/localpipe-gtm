# Claude Code for GTM

Why a lead-generation tool ships as a repo you talk to, rather than a dashboard you click.

This is context, not instructions. If you want to build a list, start with the
[tutorial](../tutorial/first-list.md).

---

## The shift

Coding agents stopped being only for engineers somewhere in 2025. The clearest evidence is
Anthropic's own marketing team: Austin Lau, a growth marketer **with no prior coding
experience**, built an agentic workflow that ingests a CSV of hundreds of live ads, flags
underperformers and generates compliant new variants, plus a Figma plugin that programmatically
produces around a hundred ad variations by swapping headlines and descriptions. Anthropic
reports per-task time dropping from roughly 30 minutes to 30 seconds
([source](https://claude.com/blog/how-anthropic-uses-claude-marketing)).

On the sales side, Anthropic published how Travis Bryant, Head of US Mid-Market GTM, runs a
**4,000-account book** — overnight territory scoring against a named rubric, producing a ranked
dashboard with per-dimension rationale
([source](https://claude.com/blog/how-an-anthropic-sales-leader-uses-claude-cowork-to-run-a-4-000-account)).

The only methodologically-described survey of GTM operators using Claude that we found — n=200,
run by Kyle Poyar and Maja Voje in spring 2026, and explicitly skewed toward advanced users —
reports that **92% saved time and 67% said it enabled workflows that were previously impossible**
([source](https://www.growthunhinged.com/p/2026-claude-code-gtm-report)). Read those numbers with
the sampling bias in mind; they describe enthusiasts, not the median seller.

Anthropic now ships first-party GTM plugins for sales, marketing, support and operations at
[anthropics/knowledge-work-plugins](https://github.com/anthropics/knowledge-work-plugins). This
repo follows the same structural conventions.

---

## The GTM engineer

The role this repo is built for has a name and a market. Clay coined **"GTM engineer"** in 2023,
defining it as "a technically skilled GTM operator who blends data engineering, systems thinking,
and go-to-market strategy" ([source](https://www.clay.com/blog/gtm-engineering)).

Bloomberry's analysis of 1,000 GTM engineering job postings (October 2025) found **205%
year-over-year growth** in new postings, roughly 100 new listings a month, and a median salary of
$127,500 ([source](https://bloomberry.com/blog/i-analyzed-1000-gtm-engineering-jobs-here-is-what-i-learned/)).

What the role actually does maps onto three rungs, in Clay's framing: get the data foundation
clean, model it into scores and attributes, then activate it into outreach. This repo lives on
rungs one and two — it produces the clean, enriched, deduplicated list. It deliberately does not
send email.

---

## Where this sits in the 2026 outbound stack

The modern stack splits cleanly into two layers, and confusing them is the most common way
people waste money.

| Layer | Job | Tools |
|---|---|---|
| **Data** | ICP definition, list building, enrichment, scoring, segmentation | Clay, Apollo, ZoomInfo, **LocalPipe** |
| **Sending** | Inbox rotation, warmup, sequencing, deliverability, reply handling | Smartlead, Instantly, Lemlist |

**This repo is squarely a data-layer tool.** It hands you a CSV. What you do with it — and
whether you do it legally and without burning your domain — is the sending layer's problem, and
[compliance.md](compliance.md) exists because that hand-off is where most operators get hurt.

### Waterfall enrichment, defined properly

The term gets used loosely. Clay's definition is precise: "a fallback chain, not a single
lookup. You line several data providers up in a fixed order, send a record to the first one, and
check whether it returns a confident result." A record only advances to provider N+1 if provider
N fails, and you are only charged for the lookup that returns data
([source](https://www.clay.com/guides/waterfall-enrichment)).

LocalPipe implements a small waterfall internally: `general_email_fallback_only: true` means the
business email is only sought when the owner email comes back empty. Same economics — pay on
success, fall back on failure.

---

## Why local is a different problem

Apollo and ZoomInfo are built on LinkedIn data. That works well for software buyers and badly for
a plumber in Mesa who has never made a LinkedIn profile. LocalPipe's stated approach is to
cross-reference business websites, Facebook, Instagram, BBB and Secretary of State filings
against Google Maps listings to find an actual named owner.

Notably, **Clay published its own Google Maps local-business recipe** — and in it, states that
its Google Maps enrichment only allows searching **one geographic region at a time**
([source](https://www.clay.com/blog/google-maps-lead-generation-for-niche-leads)). That single
constraint is why this repo makes such a point of batching: `query` and `location` are arrays, so
seven trades across sixty cities is six API requests instead of four hundred and twenty. Multi-metro
sweeps are the play this tool is shaped for.

Clay is both a competitor and a partner here — LocalPipe integrates with Clay directly, and for
teams already living in Clay tables, that path is legitimate. This repo is for people who would
rather own the pipeline in a folder they can read, diff and re-run.

---

## What agents are genuinely good at here, and what they are not

The most useful practitioner critique we found is Garrett Wolfe's
["Can Claude Code Replace Clay?"](https://garrettawolfe.substack.com/p/can-claude-code-replace-clay-whats).
His argument in favour: scoring pipelines that took one to two weeks now take one to two hours,
and deterministic work — string matching, boolean logic, dedup — runs as free Python instead of
billed tokens, which compounds enormously across hundreds of thousands of rows.

That is exactly the design of this repo. **The agent writes the job spec; the engine does the
work.** Claude never loops over ten thousand leads making API calls — a Python process does,
deterministically, at 460 requests per minute, with retries and resumability. Claude's job is
translation and judgement: which Google category did they mean, is this cost worth approving, is
this hit rate good for this vertical.

The honest gaps, consistent across every source that looked at this seriously:

- **No scheduling.** Claude Code has no persistent daemon. Recurring sweeps need cron or an
  external scheduler.
- **No state between sessions** unless you write it to disk. This repo writes everything to
  `runs/`, which is what makes `resume` work.
- **Agents are bad at knowing when they failed.** A 200 OK with an empty payload looks like
  success. This is why the engine asserts submission counts, tallies API errors, and aborts loudly
  on a dead key rather than reporting a cheerful zero.

That last point is the reason for most of the engineering in `engine/lp.py`. See
[architecture.md](architecture.md).

---

## How agencies are packaging this

Outbound agencies have started publishing Claude Code skill libraries as marketing. ColdIQ's
[GTM skills repo](https://github.com/sachacoldiq/ColdIQ-s-GTM-Skills) is the clearest example:
master skills acting as orchestrators that route to dozens of sub-skills, plus reference libraries
of sales triggers, email templates and plays.

The pattern worth stealing is orchestrator-plus-specialists: one entry point that decides which
play applies, then a focused skill per play. This repo's [`playbooks/`](../../playbooks/) folder
is the same idea in a lighter form — each play carries its own filters, its cost arithmetic and
its outreach angle, so an operator picks a play rather than assembling one.

---

## Learning more

Anthropic runs free courses including "Claude Code in Action" and tracks aimed explicitly at
non-engineers at [Anthropic Academy](https://claude.com/resources/courses). If you are a GTM
operator who has never used a terminal, start there rather than with this repo.

---

## Sources

Every claim above links to its source inline. Where a figure comes from a company that sells the
thing the figure flatters — vendor benchmarks, agency case studies, survey samples that skew to
enthusiasts — that is noted in place. Treat those as directional. The only numbers in this repo
measured directly are in the [README](../../README.md#real-numbers), and they come from two real
production runs.
