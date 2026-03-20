---
description: "Use when creating or editing RSIP Ruby code or specs. Enforces this repository's legacy Ruby + SIP parsing conventions, compatibility constraints, gem authoring standards, and RFC implementation patterns."
applyTo: "lib/**/*.rb, spec/**/*.rb, test/**/*.rb"
---
# RSIP Ruby Conventions

## Ruby Style

- Keep 2-space indentation throughout all files.
- Follow the established legacy style in touched files; do not rewrite style in untouched files.
- Prefer hash rockets (`:key => value`) where surrounding code already uses them.
- Use double-quoted strings for all string literals; do not use single quotes.
- Keep method/module/class structure and naming aligned with the `RSIP::Message` namespace hierarchy.
- Avoid broad style-only rewrites - only change style when it is directly required by your task.
- Never use em dashes or non-ASCII punctuation in code, comments, or documentation.
- Every method should get a YARD docstring, even private methods. Use `@param`, `@return`, and `@raise` tags for all public methods.
- Use `@see` for cross-references to other YARD-documented classes or methods.
- Do not add `# @api private` to public methods; reserve it for internal helpers that are technically public due to Ruby's visibility rules but are not intended for external callers.

## Module And Class Organization

- Use `extend self` for modules that act as namespaces with callable module methods (`RSIP`, `RSIP::Message`, `RSIP::Message::Parser`).
- Use classes (not modules) for objects that carry state: `SIPRequest`, `SIPResponse`, `SIPURI`, header classes.
- Nest all implementation under the `RSIP::` namespace; never define top-level constants or methods.
- Use `include` to mix in shared behavior (e.g., `Parser` includes `Header` for constants and lookups).
- Prefer composition over inheritance; avoid deep class hierarchies. For example, `SIPRequest` and `SIPResponse` are separate classes that share a common module for parsing behavior, rather than inheriting from a common parent.
- Prefer explicit module namespaces over anonymous modules or classes. For example, define `RSIP::Message::Parser` rather than an anonymous `Parser` class inside `message.rb`.
- Prefer autoloading in top level `RSIP` module for submodules and classes, rather than requiring files at the top of each file. For example:
  ```ruby
  module RSIP
    autoload :Message, 'rsip/message'
    autoload :Transport, 'rsip/transport'
  end
  ```
- Prefer requiring gems or libs in the parent module file (e.g., `rsip.rb`) rather than in individual files, to avoid circular dependencies and ensure consistent load order.
- Keep module files focused: one primary concern per file.

## Constants And Frozen Values

- Define compile-time constants for all regexes, character sets, and lookup tables at the module or class level.
- Call `.freeze` on all constant arrays and strings to prevent accidental mutation:
  ```ruby
  STRICT_REQUEST_METHODS = %w[INVITE ACK BYE CANCEL OPTIONS REGISTER].freeze
  ```
- Group related constants together at the top of the file, above method definitions.
- Use `%w[]` for word arrays and `%r{}` for regexes that contain `/` characters to avoid escaping.
- Name constants in `SCREAMING_SNAKE_CASE` that clearly describe their RFC or domain purpose.
- Do not add `# frozen_string_literal: true` magic comments - this codebase intentionally omits them for compatibility.
- Avoid defining constants inside methods or blocks; they should be at the class/module level.
- Avoid magic strings in code; if a string has special meaning (e.g., a header name, transport type), define it as a constant.

## Error Handling

- Raise `RSIP::SIPParserError` for malformed input that cannot be recovered from.
- Raise `RSIP::SIPError` for general domain-level failures (bad message type, invalid state).
- Use early returns with `nil` or `false` for lenient/recoverable parse failures, not exceptions:
  ```ruby
  return unless m = line.match(SOME_REGEXP)
  ```
- Do not rescue exceptions silently in parser paths; let them propagate to the caller.
- Do not add new exception classes without a clear domain reason; prefer the existing hierarchy.

## Gem Authoring Rules

- Keep the runtime dependency list in `rsip.gemspec` minimal - only what is required at runtime.
- Never add debugging tools (e.g., `pry`, `byebug`) as runtime dependencies; they belong in the `:development` group in `Gemfile` or as `add_development_dependency` in the gemspec.
- Follow SemVer: patch for bug fixes, minor for new backward-compatible features, major for breaking changes.
- The `VERSION` constant lives exclusively in `lib/rsip/version.rb` and is the single source of truth.
- Gemspec `files` should be driven by `git ls-files` to avoid accidentally shipping debug or temp files.
- Development-only gems (rspec, rubocop, ffaker, ruby-lsp) go in the `Gemfile` under `group :development`, not in the gemspec runtime dependencies.
- Keep `add_runtime_dependency` version constraints as permissive as is safe (`'>= x.y'` not `'~> x.y.z'`) to maximize compatibility for downstream consumers.

## RFC Implementation Conventions

- This gem intentionally does not aim for full RFC 3261 compliance; prioritize real-world telecom correctness over spec completeness.
- Always distinguish between lenient (default) and strict (`:strict => true`) behavior at public API boundaries.
  - Lenient mode: accept any method, status code, and transport; return `nil` rather than raising on unrecognized input.
  - Strict mode: validate against RFC-specified lists (`STRICT_REQUEST_METHODS`, `STRICT_URI_TRANSPORTS`, etc.) and raise `SIPParserError`.
- Define RFC-specified allowed values as named constants, not inline literals:
  ```ruby
  STRICT_REQUEST_METHODS = %w[INVITE ACK BYE CANCEL OPTIONS REGISTER REFER SUBSCRIBE NOTIFY INFO PRACK UPDATE].freeze
  ```
- Document any deliberate deviation from the RFC in a comment citing the RFC section:
  ```ruby
  # RFC 3261 s.7.1 requires CRLF; we accept bare LF for real-world compatibility.
  ```
- Preserve CRLF (`"\r\n"`) semantics in all parsing and serialization paths; do not normalize line endings silently.
- Keep URI parsing tolerant of malformed and non-UTF-8 input; encoding errors must not raise unhandled exceptions.

## SIP Parsing Rules

- Preserve support for both standard and compact SIP header names in all header parsing paths.
  - Standard: `Via`, `From`, `To`, `Contact`, `Call-ID`, `CSeq`
  - Compact: `v`, `f`, `t`, `m`, `i`, `l`
- Keep telecom-focused helpers intact: `rn`, `npdi`, `ani`, `dialcode`, prefix extraction in `SIPRequest`.
- Header values use lazy parsing: `parsed_value` is only computed on first access. Do not eagerly parse all headers.
- Preserve `with_indifferent_access` on all header maps and option hashes; string and symbol keys must both work.
- The `regenerate` method on URI/message objects must return a new object, not mutate in place.

## Safe Change Patterns

- Make minimal, targeted changes. Do not refactor surrounding code unless it is directly coupled to your change.
- Do not rename public methods or constants without adding backward-compatible aliases and coverage in specs.
- When changing a regex, verify it against both the existing specs and any RFC grammar it is derived from.
- Preserve `with_indifferent_access` on all hashes that flow across parser, request, and response layers.
- When adding a new header type, add it to both `STANDARD_FORMAT` and (if applicable) `COMPACT_FORMAT` in `header.rb`.

## Testing Rules

- Add or update RSpec tests for every parser or message behavior change, without exception.
- Both `should` and `expect` syntax are supported; match the style of the surrounding spec file.
- Use `shared_examples` for repeated test patterns across multiple header types, response codes, or URI formats.
- Reuse fixtures from `spec/support/blueprints.rb` (`INVITE`, `INVITE_WITH_COMPACT_HEADERS`, `REDIRECT`) for realistic protocol coverage.
- Do not hardcode fixture index numbers in specs (for example, `test24`, `test31` arrays in test code); use directory discovery and/or a manifest file (for example, `fixture_manifest.yml`) so fixture selection is data-driven.
- Define helper methods inside `describe` blocks instead of duplicating inline string construction.
- Prioritize edge case coverage: compact headers, repeated headers, URI params, non-UTF-8 input, and request/response detection.
- Keep test order randomized (configured in `spec_helper.rb`); never write tests that depend on execution order.
- Use the `:focus` tag during development; remove all `:focus` tags before committing.

## YARD Documentation Rules

- Every public method, class, and module in `lib/` MUST have a YARD docstring.
- Use `@param`, `@return`, `@raise`, and `@option` tags for all public method signatures.
- Every method that implements or is influenced by RFC 3261 or any other RFC MUST cite the
  relevant RFC and section directly in the YARD docstring, for example:
  ```ruby
  # RFC 3261 Section 17.2.3: transaction identification via branch parameter.
  # RFC 2782: SRV record priority and weight ordering.
  ```
- Use `@see` for cross-references to other YARD-documented classes or methods.
- Private methods should have at minimum a one-line summary docstring.
- Keep docstrings accurate and up to date when changing method behavior. If a method changes,
  update its YARD docstring in the same commit.
- Run `bundle exec yard doc` after any `lib/` change to verify zero YARD warnings.
- The generated `doc/` directory is excluded from version control via `.gitignore`.
- Add `yard` as a development dependency in both `rsip.gemspec` and `Gemfile`.
- Configure YARD output via `.yardopts` at the repository root (markup: markdown, output: doc/yard).
- Do not add `# @api private` to public methods; reserve it for internal helpers that are
  technically public due to Ruby's visibility rules but are not intended for external callers.
