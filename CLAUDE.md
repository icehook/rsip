# CLAUDE.md

RSIP Ruby gem  --  SIP message parsing and building for real-world telecom.

See `AGENTS.md` (repo root) for architecture, conventions, style, testing, and all project rules. This file holds only Claude Code session preferences.

## Common commands

```bash
bundle exec rspec                    # all tests
bundle exec rspec path/to:42         # single example
bundle exec yard stats --list-undoc  # doc coverage
ruby perf/bm.rb                      # benchmarks
```

## Architecture quick reference

Two tiers: Core (no networking, Ruby >= 3.0) and Agent (transport, Ruby >= 3.3, async gems).

Parsing: `Message.parse()` → `SIPRequest`/`SIPResponse`. Headers lazy-parsed via `parsed_value`. SIPURI immutable via `regenerate`. CRLF framing throughout.

## Agent skills

- Issues: `docs/agents/issue-tracker.md`
- Triage: `docs/agents/triage-labels.md`
- Domain: `docs/agents/domain.md`