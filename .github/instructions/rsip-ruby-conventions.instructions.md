---
description: "Use when creating or editing RSIP Ruby code or specs. Enforces this repository's legacy Ruby + SIP parsing conventions, compatibility constraints, gem authoring standards, and RFC implementation patterns."
applyTo: "lib/**/*.rb, spec/**/*.rb, test/**/*.rb"
---
# RSIP Ruby Conventions

This repository's full conventions, architecture, Ruby style, testing, and safe change patterns live in `AGENTS.md` (repo root). Read it first.

Key points:

- Core tier (`require "rsip"`): Ruby >= 2.4, no networking.
- Agent tier (`require "rsip/agent"`): Ruby >= 3.3, async gems.
- 2-space indent, legacy hash-rocket style in touched files.
- Double-quoted strings in new code.
- No `# frozen_string_literal: true`.
- Raise `SIPParserError` for malformed input; `SIPError` for domain failures.
- Lenient by default; strict mode validates RFC lists.
- Lazy header parsing via `parsed_value`.
- CRLF semantics preserved throughout.
- Add RSpec for every behavior change.