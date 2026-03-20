# RSIP Project Guidelines

This repository now has two explicit tiers:

- Core tier (`require "rsip"`): parsing, message helpers, DNS resolver, auth, proxy helpers, registrar, dialog and transaction state machines.
- Agent tier (`require "rsip/agent"`): networking and user-agent lifecycle on top of Async transports.

Keep all changes aligned with this split.

## Code Style

- Use Ruby for implementation changes in this repository.
- Keep touched files in legacy style: 2-space indentation and conservative formatting.
- Preserve surrounding hash style (many files use hash rockets, so do not mass-convert).
- Prefer double-quoted strings in new/edited code unless the local file clearly uses another pattern.
- Keep changes behavior-focused and minimal; avoid style-only rewrites.
- Never use em dashes, emojis, or decorative symbols in code, comments, docs, or instructions.

## Runtime And Compatibility

- Core tier remains compatible with Ruby >= 2.4.
- Agent tier requires Ruby >= 3.3 and async dependencies.
- Do not introduce agent-tier dependencies into core-tier files.
- Keep requiring behavior explicit: core users should not need async gems.

## Build, Test, And Verification

- Install dependencies: `bundle install`
- Run all tests: `bundle exec rspec`
- Run one spec file: `bundle exec rspec spec/lib/rsip/message/sip_request_spec.rb`
- Run one example: `bundle exec rspec spec/lib/rsip/message/sip_request_spec.rb:42`
- Run benchmark: `ruby perf/bm.rb`
- Build gem: `gem build rsip.gemspec`

When behavior changes, run the narrowest relevant spec first, then broader coverage if risk is cross-cutting.

## Architecture Overview

- Top-level load path and dependencies are defined in `lib/rsip.rb`.
- Primary parse entry point is `RSIP::Message.parse` in `lib/rsip/message.rb`.
- Parser and URI handling live in `lib/rsip/message/parser.rb` and `lib/rsip/message/sip_uri.rb`.
- Header parsing, typed header classes, and compact-header support live in `lib/rsip/message/headers/`.
- Dialog logic lives in `lib/rsip/dialog.rb`.
- RFC 3261 transaction FSMs live in `lib/rsip/transaction/` and are intentionally pure.
- Proxy helpers live in `lib/rsip/proxy/`.
- Digest auth helpers live in `lib/rsip/auth/`.
- Registrar behavior lives in `lib/rsip/registrar.rb`.
- DNS transport-resolution behavior lives in `lib/rsip/message/resolver.rb` and `lib/rsip/resolver/`.
- Agent-tier transport and lifecycle behavior live in `lib/rsip/transport/` and `lib/rsip/agent/`.

## Protocol And Behavior Invariants

- Preserve SIP framing semantics, especially CRLF (`"\r\n"`) rules.
- Preserve support for standard and compact SIP header names.
- Preserve lazy header parsing via `parsed_value`.
- Preserve indifferent-access behavior for parser and message hashes where currently expected.
- Preserve immutable-style URI regeneration (`regenerate` returns a new object).
- Keep parser tolerance for malformed and non-UTF-8 URI input unless strict behavior is explicitly being changed.
- Keep transaction/dialog state transitions deterministic and free of hidden I/O.

## Testing Conventions

- Always add or update RSpec coverage when changing behavior.
- Reuse realistic fixtures from `spec/support/blueprints.rb` when possible.
- Match local spec style (`should` vs `expect`) in touched files.
- Prioritize edge-case coverage: compact headers, repeated headers, URI params, encoding edge cases, request/response detection, and transaction/dialog transitions.
- Do not hardcode SIPIT fixture indexes; use manifest or fixture discovery patterns.

## Documentation Conventions

- Keep user-facing docs in `docs/` with lowercase snake_case filenames.
- Update `docs/README.md` index when adding new docs.
- Keep docs aligned with Diataxis intent per file.
- Use language-tagged fenced code blocks.
- Keep cross-links relative within the repository.

## Key References

- `CLAUDE.md`
- `.github/instructions/rsip-ruby-conventions.instructions.md`
- `README.md`
- `lib/rsip.rb`
- `lib/rsip/message.rb`
- `lib/rsip/agent.rb`
- `lib/rsip/transaction/`
- `lib/rsip/transport/`
- `spec/support/blueprints.rb`
