# CLAUDE.md

This file provides guidance to Claude Code (claude.ai/code) when working with code in this repository.

## Project Overview

RSIP is a Ruby gem for parsing and building SIP (Session Initiation Protocol) messages. It intentionally does not aim for full RFC compliance — it focuses on practical, real-world telecom use cases (NPDI, routing numbers, ANI extraction, dial codes, etc.).

**Version:** 0.6.0 | **Author:** <klarrimore@icehook.com> | **Repo:** github.com/icehook/rsip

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

RSIP is organized into two explicit tiers:

- **Core tier** (`require "rsip"`): SIP message parsing and building, protocol helpers, state machines. Ruby >= 2.4. No networking.
- **Agent tier** (`require "rsip/agent"`): Transport layer, registration, outbound, and UA lifecycle. Ruby >= 3.3. Requires async gems.

Core parsing flow:

```
Raw SIP string → Message.parse() → SIPRequest or SIPResponse
                                      ↓
                              headers_by_key() → Header classes → parsed_value (lazy)
                              request_uri()    → SIPURI → SIPUser (with params)
```

### Key Classes

- **`RSIP::Message`** — Entry point. `Message.parse(string)` splits on `\r\n\r\n`, detects request vs response from the first line, parses headers into a hash keyed by header name. Also exposes `lazy_parse` and `deep_parse` entry points.

- **`RSIP::Message::SIPRequest`** — INVITE, BYE, etc. Domain methods for telecom: `dialcode(regexp)`, `ani(regexp)`, `call_id`, `prefix(regexp)`, `rn`, `npdi`. Builds responses via `build_sip_response(status, headers, options)`. Method predicates: `invite?`, `bye?`, `cancel?`, etc.

- **`RSIP::Message::SIPResponse`** — Status code + reason. `SIPResponse.build(version, status, headers, options)` constructs responses.

- **`RSIP::Message::SIPURI`** — Parses `sip:user:password@host:port;params?headers` and `tel:` URIs. `regenerate(options)` creates modified copies (immutable pattern). Contains a `SIPUser` for the user part with parameters like `npdi`, `rn`.

- **`RSIP::Message::Parser`** — Regex-based parsing module. Key patterns: `REQUEST_LINE_REGEXP`, `RESPONSE_LINE_REGEXP`, `URI_REGEXP`, `USER_REGEXP`. Methods: `parse_uri`, `parse_request_line`, `parse_response_line`, `parse_address_of_record`.

- **`RSIP::Message::Header`** — Header classes in `lib/rsip/message/headers/`. Each header type (To, From, Via, Contact, CSeq, etc.) knows its `default_name` and `compact_name`. Values are lazy-parsed via `parsed_value`.

- **`RSIP::Message::MessageHelper`** — RFC 3428 MESSAGE request builder. `build_message` (aliased `build`) constructs a `SIPRequest` with method `MESSAGE` and auto-computed `Content-Length`.

- **`RSIP::Message::Framing`** — RFC 3261 Section 7.5 framing constants and helpers (`CRLF`, `HEADER_BODY_SEPARATOR`, `frame_headers`, `frame_body`, `validate_framing`).

- **`RSIP::Message::Resolver`** — RFC 3263 DNS-based SIP server location (NAPTR/SRV/A/AAAA).

- **`RSIP::Dialog`** — RFC 3261 Section 12 dialog state machine. `from_uac`/`from_uas` factories, `confirm!`/`terminate!` transitions, `validate_in_dialog_request`, `route_request`.

- **`RSIP::Transaction::*`** — Pure RFC 3261 Section 17 state machines for INVITE/non-INVITE client/server transactions. No I/O; return `Result` structs with `:state` and `:actions`. `Transaction::Layer` is the registry.

- **`RSIP::Proxy::ViaHelper`** — RFC 3261 Section 16 Via header helpers: `add_via`, `remove_top_via`, `validate_top_via`, `decrement_max_forwards`.

- **`RSIP::Proxy::StatelessForwarder`** — RFC 3261 Section 16 stateless proxy forwarding: `forward`, `add_record_route`, `strip_route`.

- **`RSIP::Auth::DigestChallenge` / `RSIP::Auth::DigestResponse`** — RFC 3261 Section 22.2 / RFC 7616 server-side challenge generation and client-side credential computation.

- **`RSIP::Registrar`** — In-memory RFC 3261 Section 10 registrar with REGISTER processing and binding lookup.

- **`RSIP::Grammar`** — ABNF grammar rule registry with `define_rule`, `rule`, and `validate` APIs backed by SIP grammar rules from RFC 3261.

- **`RSIP::ResponseCode`** — Wraps a SIP status integer with category semantics and predicates (`provisional?`, `success?`, `redirect?`, etc.).

- **`RSIP::SDP`** — Minimal RFC 4566 SDP parser for media line and codec extraction.

- **`RSIP::Transport::UDP`** — UDP socket wrapper with MTU guard (default 1300 bytes). Loaded by `require "rsip/agent"`.

- **`RSIP::Transport::TCP`** — Pooled TCP connection manager with Content-Length framing (RFC 3261 Section 18.4). Loaded by `require "rsip/agent"`.

- **`RSIP::Transport::WebSocket`** — WebSocket transport wrapping `Async::WebSocket::Client`. Loaded by `require "rsip/agent"`.

- **`RSIP::Transport::Manager`** — Selects UDP or TCP based on payload size, stamps Via headers via `ViaHelper`, dispatches messages, and optionally matches inbound messages to active transactions. Loaded by `require "rsip/agent"`.

- **`RSIP::Tree` / `RSIP::CharTree`** — Utility n-ary tree and character trie for prefix-based routing/pricing lookups.

### Design Patterns

- **Lazy header parsing**: Headers are stored raw and only parsed to structured objects on access via `parsed_value`.
- **Immutable URI modification**: `SIPURI#regenerate(options)` returns a new object rather than mutating.
- **Compact header support**: Both standard (`Via`) and compact (`v`) header names are handled transparently.
- **Pure state machines**: Transaction and dialog FSMs perform no I/O and return `Result` value objects.
- **Two-tier loading**: Core parsing has no async dependencies; agent tier is an explicit opt-in via `require "rsip/agent"`.

## Dependencies

**Core tier** (`require "rsip"`, Ruby >= 2.4): `activesupport >= 4.0`, `hashie >= 2.1.1`, `i18n >= 0.6.1`, `multi_json >= 1.1`.

**Agent tier** (`require "rsip/agent"`, Ruby >= 3.3, optional): `async ~> 2.0`, `async-io ~> 1.0`, `async-websocket ~> 0.26`, `io-event ~> 1.0`.

Dev: `rspec ~> 3.0`, `yard >= 0.9.20`, `rubocop >= 0.80.0`, `pry >= 0.9.12.0`, `ffaker >= 1.13.0`, `factory_bot >= 5.0.2`, `faker >= 2.19.0`.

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

## User-Facing Documentation

User-facing documentation lives in two places:

- **`/README.md`** (root) -- installation, quick start, and a comprehensive API overview for gem
  consumers. Keep it example-driven and scannable.
- **`/docs/`** -- deeper guides, architectural references, security models, and transport details.
  See `docs/README.md` for the index and full documentation conventions.

### File naming convention

All documentation files in `docs/` use **lowercase snake_case** with a `.md` extension:

```
docs/agent.md
docs/transport.md
docs/security.md
docs/architecture_blueprint.md
```

Do not use uppercase, PascalCase, or hyphen-separated names for new documentation files.

### Document types (Diátaxis)

Each document must serve exactly one primary purpose:

| Type | Use for |
|------|---------|
| Tutorial | Step-by-step learning from scratch |
| How-to guide | Accomplishing a specific task |
| Reference | Complete option/method/constant listing |
| Explanation | Why something works the way it does |

When writing or reviewing documentation, check that the type is consistent throughout the
document. Mix-ups (e.g., tutorial steps buried in a reference document) make documentation
harder to navigate. Add to `docs/README.md`'s Document Index whenever a new file is created.

## Agent skills

### Issue tracker

Issues live in GitHub Issues. See `docs/agents/issue-tracker.md`.

### Triage labels

Five canonical roles using default label strings. See `docs/agents/triage-labels.md`.

### Domain docs

Single-context layout at repo root. See `docs/agents/domain.md`.
