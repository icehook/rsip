# CLAUDE.md

Read `AGENTS.md` at the repo root before acting. It is the single source of truth for RSIP:
commands, surgical-change rules, Ruby style, error handling, the parse contract, tier
architecture, testing, docs, and pointers to the deeper reference material.

Nothing is duplicated here, so this file never disagrees with it.

## Agent skills

### Issue tracker

Issues are tracked as GitHub issues via the `gh` CLI. See `docs/agents/issue-tracker.md`.

### Triage labels

Five canonical roles map to identically named labels (`needs-triage`, `needs-info`, `ready-for-agent`, `ready-for-human`, `wontfix`). See `docs/agents/triage-labels.md`.

### Domain docs

Single-context: one `CONTEXT.md` at the repo root plus `docs/adr/`. See `docs/agents/domain.md`.
