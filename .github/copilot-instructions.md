# RSIP Project Guidelines

## Code Style

- Use Ruby for implementation changes in this repository.
- Keep existing legacy style in touched files: 2-space indentation and conservative formatting.
- Preserve established hash style in context (many files use hash rockets like `:key => value`).
- Keep changes minimal and behavior-focused; avoid style-only rewrites.
- Never use em dashes or non-standard punctuation in code, code comments, or documentation.
- Never use emojis in code, code comments, or documentation.
- Never use things like ✅ or ❌ in code, code comments, or instructions, or documentation.
- Use double quotes for strings where existing code does, change when come accross them, but do not change style in untouched files.

## Build And Test

- Install dependencies: `bundle install`
- Run all tests: `bundle exec rspec`
- Run one spec file: `bundle exec rspec spec/lib/rsip/message/sip_request_spec.rb`
- Run one example: `bundle exec rspec spec/lib/rsip/message/sip_request_spec.rb:42`
- Run benchmarks: `ruby perf/bm.rb`
- Build gem: `gem build rsip.gemspec`

## Architecture

- Entry point: `RSIP::Message.parse` in `lib/rsip/message.rb`.
- Parsing flow: raw SIP string -> `SIPRequest` or `SIPResponse`.
- URI parsing and telecom extraction live in `lib/rsip/message/parser.rb` and `lib/rsip/message/sip_uri.rb`.
- Header parsing and compact-header support live in `lib/rsip/message/headers/header.rb`.
- Request telecom helpers (`dialcode`, `ani`, `rn`, `npdi`) live in `lib/rsip/message/sip_request.rb`.

## Conventions That Matter

- Preserve SIP CRLF semantics (`"\r\n"`) in parsing and serialization logic.
- Keep support for both standard and compact SIP headers (for example `Via` and `v`).
- Preserve lazy header parsing behavior (parse on access via `parsed_value`).
- Preserve indifferent hash access patterns (`with_indifferent_access`) across parser/request/response code.
- Keep URI regeneration behavior immutable (`regenerate` returns a new object).
- Maintain tolerance for malformed/non-UTF-8 URI input in parser paths.

## Testing Conventions

- Always add or update RSpec coverage for parser/message behavior changes.
- Reuse realistic fixtures in `spec/support/blueprints.rb` (`INVITE`, `INVITE_WITH_COMPACT_HEADERS`, `REDIRECT`).
- Keep spec style consistent with the existing suite and `spec/spec_helper.rb` configuration.
- Prioritize edge cases: compact headers, repeated headers, URI params, invalid encoding, request/response detection.

## Key References

- `CLAUDE.md`
- `.github/instructions/rsip-ruby-conventions.instructions.md`
- `lib/rsip/message.rb`
- `lib/rsip/message/parser.rb`
- `lib/rsip/message/sip_request.rb`
- `lib/rsip/message/sip_response.rb`
- `lib/rsip/message/sip_uri.rb`
- `lib/rsip/message/headers/header.rb`
- `spec/support/blueprints.rb`
