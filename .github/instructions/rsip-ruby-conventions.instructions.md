---
description: "Use when creating or editing RSIP Ruby code or specs. Enforces this repository's legacy Ruby + SIP parsing conventions, compatibility constraints, and test patterns."
applyTo: "lib/**/*.rb, spec/**/*.rb, test/**/*.rb"
---
# RSIP Ruby Conventions

## Preserve Existing Ruby Style

- Keep 2-space indentation.
- Follow the repository's established legacy style in existing files.
- Prefer hash rockets (`:key => value`) where surrounding code already uses them.
- Keep method/module/class structure and naming aligned with existing `RSIP::Message` namespaces.
- Avoid broad style-only rewrites in touched files.
- Use double quotes for strings where existing code does, change when come accross them, but do not change style in untouched files.

## Maintain Compatibility Expectations

- Treat this gem as compatibility-focused and conservative with dependencies.
- Do not introduce modern Ruby syntax if it reduces compatibility with older Ruby/ActiveSupport patterns already used here.
- Continue using ActiveSupport helpers already relied on in the code (`with_indifferent_access`, `blank?`).

## SIP Parsing And Message Rules

- Preserve CRLF semantics (`"\r\n"`) for SIP message parsing and serialization paths.
- When changing parser behavior, preserve support for both normal and compact SIP header names.
- Keep telecom-focused behavior intact (`rn`, `npdi`, `ani`, `dialcode`, prefix extraction).
- Keep URI/AOR parsing tolerant of malformed or non-UTF-8 inputs.

## Safe Change Patterns

- Make minimal, targeted changes around regex and parser logic.
- Do not rename public methods or constants without adding compatibility coverage.
- Preserve `with_indifferent_access` behavior for hashes that are consumed across parser/request/response layers.

## Testing Rules

- Add or update RSpec tests for every parser or message behavior change.
- Keep spec style consistent with this repository's RSpec configuration, including `should` syntax where used.
- Reuse SIP fixtures in `spec/support/blueprints.rb` for realistic protocol coverage.
- Prefer focused tests for edge cases: compact headers, repeated headers, URI params, invalid encoding, and request/response detection.
