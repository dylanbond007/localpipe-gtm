# Documentation

Organized by what you're trying to do, following the
[Diátaxis](https://diataxis.fr/) framework.

## Start here

**[Tutorial: your first list](tutorial/first-list.md)** — a guided end-to-end run in about ten
minutes. Start here even if you're experienced; it's the fastest way to see how the pieces fit.

## How-to guides

Task-focused, for when you know what you want:

- **[Enrich a CSV you already have](how-to/enrich-existing-csv.md)** — Apollo export, CRM dump,
  purchased list. Skips the scrape entirely.
- **[Control costs](how-to/control-costs.md)** — caps, pilots, the per-pair multiplier, and the
  two-phase pattern that censuses a market for free.
- **[Troubleshooting](how-to/troubleshooting.md)** — every error and its fix.

## Reference

Complete and dry, for looking things up:

- **[Job spec](reference/job-spec.md)** — every field, type, default and interaction.
- **[CLI](reference/cli.md)** — every command, the run directory layout, every CSV column.
- **[Credits](reference/credits.md)** — what each field costs, and why LocalPipe's own published
  rates disagree with each other.

## Explanation

Understanding-oriented, for when you want to know why:

- **[Architecture](explanation/architecture.md)** — how the engine works and why it's built this
  way. Read this before writing your own LocalPipe integration.
- **[Compliance and deliverability](explanation/compliance.md)** — CAN-SPAM, GDPR, PECR, CASL,
  TCPA and the deliverability rules that decide whether your domain survives. **Read before you
  send anything.**
- **[Claude Code for GTM](explanation/claude-code-for-gtm.md)** — where this fits in the 2026
  outbound stack, what the GTM engineer role actually is, and what agents are and aren't good at.

## Playbooks

Ready-to-run vertical plays live in [`../playbooks/`](../playbooks/) — each with a complete job
spec, worked cost arithmetic, and the outreach angle.

## Also

- [CLAUDE.md](../CLAUDE.md) — the protocol Claude follows in this repo. Worth reading even if
  you only use the CLI; it documents the decision rules.
- [SECURITY.md](../SECURITY.md) — API key handling and the personal data you'll be holding.
- [CONTRIBUTING.md](../CONTRIBUTING.md) — including the seven rules the engine must never break.
