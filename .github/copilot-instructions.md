# RSIP Project Guidelines

`AGENTS.md` is the single source of truth for project conventions, architecture, Ruby style, testing, and safe change patterns. Read it first.

This project is a Ruby gem for parsing and building SIP messages, focused on real-world telecom.

- Core tier (`require "rsip"`): Ruby >= 3.0, no networking.
- Agent tier (`require "rsip/agent"`): Ruby >= 3.3, async gems.

## Key references

- `AGENTS.md`  --  all project rules
- `CLAUDE.md`  --  Claude Code session starters
- `lib/rsip.rb`  --  top-level load path
- `lib/rsip/message.rb`  --  primary parse entry point
- `spec/support/blueprints.rb`  --  SIP message fixtures