# CLAUDE.md

This file provides guidance to Claude Code (claude.ai/code) when working with code in this repository.

## Project Overview

RSIP is a Ruby gem for parsing and building SIP (Session Initiation Protocol) messages. It intentionally does not aim for full RFC compliance — it focuses on practical, real-world telecom use cases (NPDI, routing numbers, ANI extraction, dial codes, etc.).

**Version:** 0.2.9 | **Author:** <klarrimore@icehook.com> | **Repo:** github.com/icehook/rsip

## Common Commands

```bash
# Install dependencies
bundle install

# Run all tests
bundle exec rspec

# Run a single test file
bundle exec rspec spec/lib/rsip/message/sip_request_spec.rb

# Run a specific example by line number
bundle exec rspec spec/lib/rsip/message/sip_request_spec.rb:42

# Generate YARD documentation
bundle exec yard doc

# Check YARD coverage (lists undocumented objects)
bundle exec yard stats --list-undoc

# Performance benchmarks
ruby perf/bm.rb

# Build the gem
gem build rsip.gemspec
```

No linter is configured. RSpec config is in `.rspec` and `spec_helper.rb` (RSpec 3 style, color, progress format). Tests use RSpec ~> 3.0.

## Architecture

All code lives under the `RSIP` module. The core flow:

```
Raw SIP string → Message.parse() → SIPRequest or SIPResponse
                                      ↓
                              headers_by_key() → Header classes → parsed_value (lazy)
                              request_uri()    → SIPURI → SIPUser (with params)
```

### Key Classes

- **`RSIP::Message`** — Entry point. `Message.parse(string)` splits on `\r\n\r\n`, detects request vs response from the first line, parses headers into a hash keyed by header name.

- **`RSIP::Message::SIPRequest`** — INVITE, BYE, etc. Domain methods for telecom: `dialcode(regexp)`, `ani(regexp)`, `call_id`, `prefix(regexp)`, `rn`, `npdi`. Builds responses via `build_sip_response(status, headers, options)`.

- **`RSIP::Message::SIPResponse`** — Status code + reason. `SIPResponse.build(version, status, headers, options)` constructs responses. `BASE_HEADER_KEYS` defines which headers copy from request to response.

- **`RSIP::Message::SIPURI`** — Parses `sip:user:password@host:port;params?headers` and `tel:` URIs. `regenerate(options)` creates modified copies (immutable pattern). Contains a `SIPUser` for the user part with parameters like `npdi`, `rn`.

- **`RSIP::Message::Parser`** — Regex-based parsing module. Key patterns: `REQUEST_LINE_REGEXP`, `RESPONSE_LINE_REGEXP`, `URI_REGEXP`, `USER_REGEXP`, `URI_FROM_AOR_REGEXP`. Methods: `parse_uri`, `parse_request_line`, `parse_response_line`, `parse_address_of_record`.

- **`RSIP::Message::Header`** — Header classes in `lib/rsip/message/headers/`. Each header type (To, From, Via, Contact, CSeq, etc.) knows its `default_name` and `compact_name` (RFC 3261 compact forms: `v`, `f`, `t`, `m`, `i`, `c`, `l`, `k`). Values are lazy-parsed via `parsed_value`.

- **`RSIP::Tree` / `RSIP::CharTree`** — Utility n-ary tree and character trie for prefix-based routing/pricing lookups.

### Design Patterns

- **Lazy header parsing**: Headers are stored raw and only parsed to structured objects on access via `parsed_value`.
- **Immutable URI modification**: `SIPURI#regenerate(options)` returns a new object rather than mutating.
- **Compact header support**: Both standard (`Via`) and compact (`v`) header names are handled transparently.

## Dependencies

Runtime: `activesupport ~> 4.0.0`, `multi_json >= 1.1`, `hashie >= 2.1.1`, `i18n ~> 0.6.1`, `pry`. Platform-specific JSON: `yajl-ruby` (MRI) / `json-jruby` (JRuby).

Dev: `rspec ~> 3.0`, `ffaker >= 1.13.0`, `yard >= 0.9.20`.

## Test Data

`spec/support/blueprints.rb` contains full SIP message fixtures: `INVITE` (with SDP body), `INVITE_WITH_COMPACT_HEADERS`, and `REDIRECT` (300 response). These are the primary test inputs.

## YARD Documentation

All public methods, classes, and modules in `lib/` carry YARD docstrings. Every method that implements RFC behavior cites the relevant RFC and section directly in the docstring, for example:

```ruby
# RFC 3261 Section 17.2.3: transaction ID = branch + method.
# @param ...
# @return ...
```

Run `bundle exec yard doc` to regenerate HTML docs into `doc/yard/` (excluded from version control).
Run `bundle exec yard stats --list-undoc` to check documentation coverage.
