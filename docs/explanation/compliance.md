# Compliance and deliverability

**This is not legal advice.** It is an operator's briefing, written to be accurate as of
February 2026, so you know which questions to take to counsel. Laws differ by jurisdiction and
change; verify anything you rely on. Where something is genuinely unsettled or varies by
country, this document says so instead of pretending otherwise.

---

## The one distinction that drives everything

This engine returns two very different kinds of email, and they carry different legal weight.

| Field | What it is | Legal character |
|---|---|---|
| `business_email` | `info@`, `contact@`, `hello@` | Generally **not personal data** under GDPR — no identifiable individual |
| `owner_email` | `jane.smith@acme.com` | **Personal data**, unambiguously. Full GDPR machinery applies |

`owner_name`, `owner_first_name`, `owner_last_name` and `owner_phone` are personal data too.

The important caveat: a role mailbox used by exactly one identifiable person — very common at a
two-person plumbing firm — can still be personal data. Size of business matters here.

**Practical consequence:** the `business_email` path is meaningfully lower-risk than the
`owner_email` path. If you are selling into the EU or UK and want to reduce exposure, running
with `want_general_email: true` and owner enrichment off is a real risk-reduction lever, not a
cosmetic one.

---

## United States — email (CAN-SPAM)

CAN-SPAM is **opt-out, not opt-in**. You may send a first cold email to a business without prior
consent. There is no B2B exemption from its content rules.

Four hard requirements ([15 U.S.C. §7704(a)](https://www.law.cornell.edu/uscode/text/15/7704)):

1. Header, From, Reply-To and routing information must not be false or misleading, and must
   identify you.
2. The subject line must not mislead about the message's contents.
3. Clear identification that the message is an advertisement or solicitation.
4. A valid **physical postal address**.

Plus an opt-out mechanism that stays live **at least 30 days** after you send, and opt-outs
honored within **10 business days** — widely misquoted as 10 calendar days. Operationally,
honor them within 24–48 hours; there is no upside to using the full window.

**The provision that matters most for a scrape-and-send pipeline:** §7704(b)(1) makes it unlawful
to send to an address harvested by automated means from a website that, at the time, carried a
notice saying it would not transfer addresses for emailing. That is an *aggravated violation* and
unlocks treble damages. Whether it bites depends on the source page and whether the contact was
harvested or independently discovered.

**Exposure:** FTC civil penalties run up to roughly **$53,088 per individual email** with no
aggregate cap (2025 adjustment; no 2026 adjustment was published, so 2025 levels persist —
verify against [16 CFR 1.98](https://www.ecfr.gov/current/title-16/chapter-I/subchapter-A/part-1/subpart-L/section-1.98)
before relying on the figure). State AGs may recover up to $250 per violation, capped at $2M.
There is **no private right of action** — individuals cannot sue you for email. That is the
structural reason phone risk is far higher than email risk in the US.

---

## EU and UK — email (GDPR, PECR, ePrivacy)

If any contact is in the EU or UK, `owner_email` processing needs a lawful basis under
Article 6. In practice that is **legitimate interests**, Art 6(1)(f).

[Recital 47](https://gdpr-info.eu/recitals/no-47/) explicitly contemplates direct marketing as a
legitimate interest — but it pivots on whether the person could *reasonably expect* the
processing given how the data was collected, and points to "a relevant and appropriate
relationship" between you and them. With scraped data there is no prior relationship, so the
balancing test is exactly where the risk concentrates.

**Write the Legitimate Interests Assessment down before you send** — purpose test, necessity
test, balancing test. Reconstructing one after a complaint is not credible.

**Article 14 is the duty most cold outreach silently breaches.** Because you did not get the data
from the person, you must tell them: who you are, the purposes and legal basis, the categories of
data, retention, their rights, their right to complain to a supervisory authority, and — the one
everyone omits — **the source you got it from**. Timing: within one month, or at first
communication if sooner. The "disproportionate effort" exemption in 14(5)(b) is aimed at
archiving and research; do not lean on it for commercial prospecting.

**[Article 21](https://gdpr-info.eu/art-21-gdpr/) objection to direct marketing is absolute.** No
balancing, no override. It must be brought to their attention "clearly and separately" at first
contact. Operationally: a permanent global suppression list, and an unsubscribe line that is
visually distinct rather than buried in your signature.

**Exposure:** lawful-basis and data-subject-rights breaches sit in the **higher tier** —
€20,000,000 or 4% of worldwide annual turnover, whichever is greater
([Art 83(5)](https://gdpr-info.eu/art-83-gdpr/)).

### UK specifics

PECR reg 22 restricts unsolicited email to **individual subscribers**. Limited companies and LLPs
are corporate subscribers and are exempt — but the ICO treats **sole traders and most
partnerships as individual subscribers**. A plumber, an independent dentist, a single-location
med spa: very often sole traders. **A UK list scraped from Maps cannot be treated as uniformly
corporate.** Segment by entity type or you are guessing.

UK PECR fines rose from the old £500,000 cap to UK GDPR levels — **£17.5m or 4% of global
turnover** — under the Data (Use and Access) Act 2025, in force from February 2026. Any guidance
still citing £500k is out of date.

### ePrivacy is not one rule

The ePrivacy Directive was transposed differently in every member state. Some — Germany and Italy
are the commonly cited strict cases — require opt-in consent even for B2B email. **Route by
country; do not run one "EU policy."** This is the most jurisdiction-dependent item in this
document, and the one you should most want a local lawyer's read on.

---

## Canada — email (CASL)

CASL is **opt-in by default** and the strictest of the three regimes.

What makes Maps-sourced outreach workable is the **conspicuous publication** exception
(s.10(9)(b)): implied consent exists where the address was conspicuously published, was *not*
accompanied by a statement declining unsolicited messages, **and** your message is relevant to
that person's business role. All three must hold — relevance is a substantive limit, not
boilerplate. A published `info@` on a plumber's website, messaged about plumbing software,
qualifies. The same address messaged about crypto does not.

Content rules are stricter than CAN-SPAM: identify yourself, give a mailing address plus phone,
email or website, keep that contact information **valid 60 days**, and honor unsubscribes within
**10 business days at no cost**. Build to the stricter of the CAN-SPAM 30-day and CASL 60-day
numbers.

**Exposure:** administrative penalties up to **$1M per violation for an individual and $10M for a
business**. The private right of action exists in the statute but has been suspended since 2017 —
real enforcement to date has been far below the caps, but the ceiling is real and the suspended
private right could be revived.

**The sender bears the burden of proving consent.** Keep your provenance records.

---

## Phones — the highest-risk path in this entire pipeline

`want_phone: true` is the most expensive field in the engine at 10 credits. It can cost
considerably more than that.

The [TCPA](https://www.law.cornell.edu/uscode/text/47/227) has a **private right of action** with
statutory damages of **$500 per call**, trebled to **$1,500** for willful violations. Unlike
CAN-SPAM, individuals sue directly, and per-call damages aggregate into class actions fast. The
FCC treats **SMS as a call**, so texting scraped numbers is squarely in scope.

**Why scraped owner mobiles are the worst case:** the National DNC Registry protects residential
subscribers. Pure business lines aren't validly registrable and the TSR has a B2B exemption. But
the FCC treats a cell number on the Registry as **presumptively residential**, and the Ninth
Circuit (*Chennette v. Porch.com*) held that mixed-use numbers on the Registry are presumptively
residential **with the caller bearing the burden** of proving otherwise. A sole proprietor's
personal cell used for business is a residential line, fully DNC-protected.

An enrichment that returns an owner's *direct* line is generating precisely the population where
the B2B exemption is least reliable.

**If you dial or text scraped numbers:**

- Scrub against the National DNC Registry and your internal DNC list before every campaign
- Manual dialing avoids the autodialer prong; prerecorded voice does not
- Honor revocation keywords — *stop, quit, revoke, opt out, cancel, unsubscribe, end* — within
  10 business days (in force since April 2025). One confirmatory opt-out text within 5 minutes is
  permitted; it must carry no promotional content
- Keep consent and provenance records; the burden of proof is yours
- Check state law — several are stricter than federal, with their own private rights of action

---

## Deliverability — the part that hurts you fastest

Legal risk is slow. Domain damage is immediate, and it is the failure mode most operators
actually hit.

**This is why `business_email` results are marked unverified.** They are the highest-ranked
candidates discovered for a domain — plausible, not confirmed. Sending to them unverified is the
single fastest way to burn a sending domain.

Run every unverified address through MillionVerifier, NeverBounce or ZeroBounce first. Verified
`owner_email` results do not need this.

### The numbers your mailbox providers actually publish

[Gmail](https://support.google.com/a/answer/81126) applies strict requirements above **5,000
messages/day**:

- SPF **and** DKIM, plus a DMARC record (policy may be `p=none`)
- DMARC **alignment** — the From: domain must align with the SPF or DKIM domain
- Valid forward and reverse DNS; TLS
- One-click unsubscribe (RFC 8058) for marketing mail
- **Spam rate below 0.10%**, and never at or above **0.30%**

[Microsoft](https://techcommunity.microsoft.com/blog/microsoftdefenderforoffice365blog/strengthening-email-ecosystem-outlook%e2%80%99s-new-requirements-for-high%e2%80%90volume-senders/4399730)
enforced the same 5,000/day authentication bar from May 2025. Non-compliant mail goes to Junk or
is rejected outright. **Once your domain crosses that threshold the requirements keep applying
even if volume later drops** — you cannot un-ring it by slowing down.

### Practical rules

- **Never send from your primary domain.** Use a separate sending domain so a mistake cannot
  take down your real email.
- **Warm up.** Both Google and M3AAWG document this — start low with engaged recipients, ramp
  gradually, avoid volume spikes. It is vendor-documented practice, not folklore.
- **Suppress hard bounces immediately and permanently.** Any address returning "no such user"
  must never be mailed again; permanent-failure volume is a direct input to your sender
  reputation.
- **Watch spam traps.** Recycled traps are exactly what stale scraped lists hit.
- **Keep sending patterns consistent** on one domain over time — reputation accrues gradually.

---

## The operator's checklist

Before any list from this repo goes into a sending tool:

- [ ] Verified every `business_email` through a verification provider
- [ ] Segmented: verified owner emails, verify-first business emails, no-email — sent as separate
      campaigns, never blended
- [ ] Deduplicated against CRM and suppression lists
- [ ] Sending from a separate, warmed domain with SPF, DKIM and aligned DMARC
- [ ] Every message carries a real identity, a physical postal address and a working one-click
      unsubscribe
- [ ] A global suppression list exists and unsubscribes hit it permanently
- [ ] For EU/UK contacts: a written LIA, and Article 14 source disclosure in the first message
- [ ] For Canada: relevance to the recipient's role can be articulated
- [ ] For phones: DNC-scrubbed, revocation keywords handled, state law checked
- [ ] You can explain, for any given contact, where the data came from

---

## Know your data source

Separately from marketing law: any platform whose data you use has its own terms, and those
terms bind whoever agreed to them. Before building a business on any data source — this one
included — understand where the data originates, what the provider's terms permit you to do
with it, and what representations the provider makes. Ask your vendor directly and get it in
writing. That is a due-diligence step, not a formality.

---

## Sources

Primary texts: [15 U.S.C. §7704](https://www.law.cornell.edu/uscode/text/15/7704) ·
[§7706](https://www.law.cornell.edu/uscode/text/15/7706) ·
[47 U.S.C. §227](https://www.law.cornell.edu/uscode/text/47/227) ·
[GDPR Art 14](https://gdpr-info.eu/art-14-gdpr/) ·
[Art 21](https://gdpr-info.eu/art-21-gdpr/) ·
[Art 83](https://gdpr-info.eu/art-83-gdpr/) ·
[Recital 47](https://gdpr-info.eu/recitals/no-47/) ·
[CASL consent guidance](https://ised-isde.canada.ca/site/canada-anti-spam-legislation/en/getting-consent-send-email) ·
[Gmail sender guidelines](https://support.google.com/a/answer/81126) ·
[M3AAWG Sender BCP](https://www.m3aawg.org/documents/en/m3aawg-sender-best-common-practices-version-30)

Regulator guidance from the FTC, ICO and CRTC is authoritative and worth reading directly at
ftc.gov, ico.org.uk and crtc.gc.ca.
