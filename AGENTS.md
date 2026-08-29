# AGENTS.md

Project-level instructions for RSIP. Overrides machine-wide defaults on conflict.

## RSIP

Ruby gem: parse and build SIP messages. Focus: real-world telecom (NPDI, routing numbers, ANI, dial codes), not full RFC compliance.

v0.6.0 | <klarrimore@icehook.com> | github.com/icehook/rsip

## Commands

```bash
bundle exec rspec                          # run all tests
bundle exec rspec path/to/spec.rb          # single file
bundle exec rspec path/to/spec.rb:42       # by line number
bundle exec yard doc                       # generate docs to doc/yard/
yard stats --list-undoc                    # check doc coverage
ruby perf/bm.rb                            # benchmarks
gem build rsip.gemspec                     # build the gem
```

RSpec config: `.rspec`, `spec_helper.rb` (RSpec 3, color, progress format).

## Dependencies

**Core** (`require "rsip"`, Ruby >= 3.0): `activesupport >= 4.0`, `hashie >= 2.1.1`, `i18n >= 0.6.1`, `multi_json >= 1.1`.

**Agent** (`require "rsip/agent"`, Ruby >= 3.3, optional): `async ~> 2.0`, `async-io ~> 1.0`, `async-websocket ~> 0.26`, `io-event ~> 1.0`.

**Dev**: `rspec ~> 3.0`, `yard >= 0.9.20`, `rubocop >= 0.80.0`, `pry >= 0.9.12.0`, `ffaker >= 1.13.0`, `factory_bot >= 5.0.2`, `faker >= 2.19.0`.

## Ruby style

- 2-space indent. Keep legacy style in touched files; no style-only rewrites.
- Hash rockets (`:key => value`) where surrounding code uses them.
- Double-quoted strings in new and edited code unless the local style clearly differs.
- No `# frozen_string_literal: true` magic comments.
- No em dashes or non-ASCII punctuation in code, comments, or docs.
- Modules: `extend self` for namespaces (where pattern exists). Classes for stateful objects.
- Nest all under `RSIP::`. Prefer composition over inheritance.
- Constants: SCREAMING_SNAKE_CASE, grouped at top of file, `.freeze` on arrays/strings.
  Use `%w[]` for word arrays, `%r{}` for regexes with `/`.
- No constants inside methods/blocks.

## Error handling

- `RSIP::SIPParserError` for unrecoverable malformed input.
- `RSIP::SIPError` for domain-level failures.
- Early return `nil`/`false` for lenient parse failures where established.
- Do not rescue silently in parser paths; let propagate.

## RFC conventions

Not full RFC 3261 compliance. Prioritize real-world telecom correctness.

- **Lenient** (default): accept any method/status/transport; return nil on unrecognized.
- **Strict** (`:strict => true`): validate against RFC lists, raise SIPParserError.
- Define RFC values as named constants, not inline literals.
- Document deliberate RFC deviation with a comment citing the section:

  ```ruby
  # RFC 3261 s.7.1 requires CRLF; we accept bare LF for real-world compatibility.
  ```

- Preserve CRLF semantics in all parsing/serialization. No silent line-ending normalization.
- URI parsing tolerant of malformed and non-UTF-8 input.
- Both standard and compact SIP headers work: Via/v, From/f, To/t, Contact/m, Call-ID/i, CSeq/l.
- Lazy header parsing via `parsed_value`. No eager parse.
- `regenerate` returns new object, no mutation.
- `with_indifferent_access` on all header maps and option hashes.

## Tiered runtime rules

- Core tier must not require async/networking gems.
- Agent tier is optional, Ruby >= 3.3. Preserve graceful LoadError for missing async deps.
- No coupling of parser/message/auth/proxy/transaction logic to agent transport.

## Architecture

Two tiers:

- **Core** (`require "rsip"`): parsing, building, state machines. Ruby >= 3.0. No networking.
- **Agent** (`require "rsip/agent"`): transport, registration, UA lifecycle. Ruby >= 3.3, async gems.

Parsing flow:

```
Raw string -> Message.parse() -> SIPRequest | SIPResponse
                                   |
                           headers_by_key() -> Header -> parsed_value (lazy)
                           request_uri()    -> SIPURI -> SIPUser (with params)
```

### Key classes by tier

**Core:**

| Class | Role |
| --- | --- |
| `Message` | Entry point. Splits on `\r\n\r\n`, dispatches request/response. lazy_parse/deep_parse |
| `SIPRequest` | INVITE/BYE/etc. Telecom: dialcode, ani, rn, npdi. Builds responses |
| `SIPResponse` | Status + reason. `.build(version, status, headers, options)` |
| `SIPURI` | sip:/tel: URIs. `regenerate(options)` for immutable copy. Contains `SIPUser` |
| `Parser` | Regex module: request/response line, URI, address-of-record |
| `Header` | Per-type classes (To, From, Via, etc.) with default_name, compact_name, lazy parsed_value |
| `MessageHelper` | RFC 3428 MESSAGE request builder |
| `Framing` | RFC 3261 S 7.5: CRLF, HEADER_BODY_SEPARATOR, frame helpers |
| `Resolver` | RFC 3263 DNS SIP location (NAPTR/SRV/A/AAAA) |
| `Dialog` | RFC 3261 S 12 state machine. from_uac/from_uas factories |
| `Transaction::*` | RFC 3261 S 17 pure FSMs (INVITE/non-INVITE, client/server). Return Result structs |
| `Proxy::ViaHelper` | RFC 3261 S 16: add/remove/validate top Via, decrement Max-Forwards |
| `Proxy::StatelessForwarder` | RFC 3261 S 16: forward, record-route, strip-route |
| `Auth::DigestChallenge/Response` | RFC 3261 S 22.2 / RFC 7616 |
| `Registrar` | In-memory RFC 3261 S 10: REGISTER processing, binding lookup |
| `Grammar` | ABNF rule registry (define_rule, rule, validate) from RFC 3261 grammar |
| `ResponseCode` | Wraps status int with category predicates |
| `SDP` | Minimal RFC 4566 parser for media lines/codecs |
| `Tree` / `CharTree` | N-ary tree + character trie for prefix routing/pricing |

**Agent tier:**

| Class | Role |
| --- | --- |
| `Transport::UDP` | UDP socket, MTU guard (1300B) |
| `Transport::TCP` | Pooled TCP, Content-Length framing (RFC 3261 S 18.4) |
| `Transport::WebSocket` | Wraps Async::WebSocket::Client |
| `Transport::Manager` | Selects UDP/TCP, stamps Via, dispatches, matches to transactions |

### Design patterns

Lazy header parsing, immutable URI regeneration, compact header support (v/Via), pure state machines (no I/O, Result structs), two-tier loading.

## Testing conventions

- Add/update RSpec for every behavior change, no exception.
- Match surrounding spec style (`should` vs `expect`).
- Prefer fixtures from `spec/support/blueprints.rb`. No hardcoded fixture index numbers.
- Edge case priority: compact headers, repeated headers, URI params, non-UTF-8, request/response detection, transaction/dialog transitions.
- Use `shared_examples` for repeated patterns across header types, URIs, response codes.
- Random order (configured in spec_helper). No order-dependent tests.
- Use `:focus` tag during dev; remove before commit.

## Safe change patterns

- Minimal, targeted changes. No refactoring of uncoupled surrounding code.
- No renaming public methods/constants without backward-compatible aliases + spec coverage.
- When changing a regex, verify against specs and any RFC grammar it derives from.
- When adding a new header type, add to both `STANDARD_FORMAT` and `COMPACT_FORMAT` in header.rb.

## Test data

`spec/support/blueprints.rb`: INVITE (SDP body), INVITE_WITH_COMPACT_HEADERS, REDIRECT (300).

## YARD docs

All public methods carry RFC-section docstrings:

```ruby
# RFC 3261 Section 17.2.3: transaction ID = branch + method.
```

Regenerate: `yard doc` -> `doc/yard/` (gitignored). Coverage check: `yard stats --list-undoc`.

## User-facing docs

Two locations: `/README.md` (quick start, API overview) and `/docs/` (deep guides). See `docs/README.md` for index.

File naming in `/docs/`: lowercase snake_case `.md`. No PascalCase or hyphens.

Diataxis: each doc gets exactly one type  --  Tutorial, How-to, Reference, or Explanation. Add to `docs/README.md` index on creation.

## Agent skills

- Issues: GitHub Issues. See `docs/agents/issue-tracker.md`
- Triage labels: five canonical roles. See `docs/agents/triage-labels.md`
- Domain docs: single-context layout at repo root. See `docs/agents/domain.md`