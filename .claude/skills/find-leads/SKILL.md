---
name: find-leads
description: Build a local-business lead list with owner contact details — Google Maps search plus owner name, verified email and direct phone enrichment. Use whenever someone describes a list of businesses they want ("find me every med spa in Scottsdale with owner emails", "plumbers across the 10 biggest Texas cities", "dentists in these zip codes without a website", "I need HVAC contractors with direct phone numbers"). Also triggers on lead list, prospect list, lead gen, territory build, TAM list, or building an outbound list of local businesses.
argument-hint: [what you want, in plain English]
allowed-tools: Bash, Read, Write, Edit, Glob, Grep, SendUserFile
---

# Build a lead list

The request: **$ARGUMENTS**

Turn it into a job spec and run it. Follow the protocol in @CLAUDE.md exactly — especially the
credit gate (step 3) and polling to `[DONE]` (step 5).

## 1. Check setup first, but only once

If `.env` doesn't exist or this is the first run of the session:

```bash
python3 engine/lp.py doctor
```

Zero credits. If it fails, fix that before anything else — see @docs/how-to/troubleshooting.md.

## 2. Resolve the vertical before you commit to it

The single most expensive mistake is scraping the wrong Google category. Check first:

```bash
python3 engine/categories.py resolve "<their words>"
```

- Confidence **≥ 0.90** → use it, move on.
- Confidence **< 0.90** → it prints alternatives. Ask which they meant. Do not guess.

For "every kind of X", see the full subcategory list:

```bash
python3 engine/categories.py expand "restaurant"
```

Remember the ceiling: **5 keywords max** per request. More than 5 is fine — the engine splits
into the minimum number of batched requests — but each extra keyword multiplies lead volume
and therefore cost.

## 3. Expand the geography honestly

"Phoenix metro" is not one location. Coverage comes from listing the suburbs:

> Phoenix, Scottsdale, Tempe, Mesa, Chandler, Gilbert, Glendale, Peoria, Surprise

**25 locations max** per request; the engine chunks beyond that. ZIP codes work and accept a
`radius_km` filter (5–80, default 25). State names work but only search the top cities — for
real coverage, list cities explicitly.

## 4. Write the spec, plan it, show them the numbers

Write to `jobs/<slug>.json`, then:

```bash
python3 engine/lp.py plan jobs/<slug>.json
```

Show the plan block verbatim. It reports `MAX LEADS` and `MAX CREDITS` — the ceiling, not a
bill, since credits are only charged when data is actually found.

**The gate:** ≤ 1,000 max credits → launch and say so. Above that, or unbounded → get an
explicit yes first. Never spend four figures of someone's credits on an inferred instruction.

## 5. Launch and stay with it

```bash
python3 engine/lp.py run jobs/<slug>.json --detach
python3 engine/lp.py status
```

Poll every 30–60s. Paste the latest status line each time so it doesn't read as a hang. Do not
end your turn before `[DONE]` or `[FAILED]`.

## 6. Deliver something they can act on

```bash
python3 scripts/preview_csv.py runs/<run>/results.csv
```

Report hit rates, then send the CSV with SendUserFile. Always state the send-readiness split:

- `owner_email` — **verified**, safe to send
- `business_email` — **unverified** on credit-based plans; run it through MillionVerifier or
  NeverBounce before it touches a sending domain

If the list is thin, say why and what would fix it (widen the category, drop `min_rating`, add
`want_general_email`) rather than quietly shipping a weak list.

## Cost reference

| Field | Credits | When to turn it on |
|---|---|---|
| `want_email` (owner) | 2 | Almost always |
| `want_general_email` | 1 | As a fallback when no owner email is found |
| `want_phone` | 5 | Only when they explicitly ask for phones — it's the expensive one |

Related: @docs/reference/job-spec.md · @playbooks/ · @docs/explanation/compliance.md
