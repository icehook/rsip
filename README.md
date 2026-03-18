# RSIP

A Ruby gem for parsing and building SIP (Session Initiation Protocol) messages, focused on practical real-world telecom use cases.

RSIP intentionally does not aim for full RFC compliance. It targets common carrier-grade needs: number portability (NPDI/RN), ANI extraction, dial code parsing, and routing-number lookups.

**Version:** 0.3.0 | **Author:** <klarrimore@icehook.com> | **Repo:** [github.com/icehook/rsip](https://github.com/icehook/rsip)

---

## Table of Contents

- [Installation](#installation)
- [Quick Start](#quick-start)
- [Parsing SIP Requests](#parsing-sip-requests)
- [Parsing SIP Responses](#parsing-sip-responses)
- [Body Parsing](#body-parsing)
- [SDP Parsing](#sdp-parsing)
- [Telecom Helpers](#telecom-helpers)
- [Header Access](#header-access)
- [URI Handling](#uri-handling)
- [Building Responses](#building-responses)
- [Response Codes](#response-codes)
- [Dialog State Machine](#dialog-state-machine)
- [DNS Resolution](#dns-resolution)
- [Grammar Validation](#grammar-validation)
- [Development](#development)
- [Interactive Console](#interactive-console)
- [Contributing](#contributing)
- [Documentation](#documentation)

---

## Installation

Add to your `Gemfile`:

```ruby
gem "rsip"
```

Or install directly:

```
gem install rsip
```

---

## Quick Start

```ruby
require "rsip"

raw = "INVITE sip:18005551234@carrier.example.com SIP/2.0\r\n" \
      "To: <sip:18005551234@carrier.example.com>\r\n" \
      "From: \"Alice\" <sip:4155550100@pbx.example.com>;tag=abc123\r\n" \
      "Call-ID: abc-123@pbx.example.com\r\n" \
      "CSeq: 1 INVITE\r\n" \
      "Via: SIP/2.0/UDP 192.0.2.1:5060;branch=z9hG4bKabc\r\n\r\n"

message = RSIP::Message.parse(raw)
# => #<RSIP::Message::SIPRequest ...>

message.method     # => "INVITE"
message.call_id    # => "abc-123@pbx.example.com"
```

---

## Parsing SIP Requests

`RSIP::Message.parse` returns an `RSIP::Message::SIPRequest` when it detects a request line.

```ruby
invite = RSIP::Message.parse(raw_invite_string)

invite.method        # => "INVITE"
invite.call_id       # => "abc-123@pbx.example.com"
invite.request_uri   # => #<RSIP::Message::SIPURI ...>
```

**Method predicates** -- one predicate per RFC 3261 method:

```ruby
invite.invite?    # => true
invite.ack?       # => false
invite.bye?       # => false
invite.register?  # => false
# also: cancel?, options?, refer?, subscribe?, notify?, info?, prack?, update?
```

**Transaction and routing helpers:**

```ruby
# Request-URI for INVITE messages (nil for non-INVITE)
invite.invite_target   # => #<RSIP::Message::SIPURI ...>

# RFC 3261 Section 17.2.3 transaction identifier (branch:method)
invite.transaction_id  # => "z9hG4bKabc:INVITE"
```

---

## Parsing SIP Responses

`RSIP::Message.parse` returns an `RSIP::Message::SIPResponse` when it detects a response line.

```ruby
raw = "SIP/2.0 300 Redirect\r\n" \
      "To: <sip:99950246380762@routengn.com>;tag=610368589\r\n" \
      "From: \"4783979336\" <sip:4783979336@7.7.7.7>;tag=3546475198-453428\r\n" \
      "Call-ID: 8052373-3546475198-453386@ny75_msc1.example.net\r\n" \
      "CSeq: 1 INVITE\r\n" \
      "Via: SIP/2.0/UDP 4.4.4.4:5060;branch=z9hG4bK159566b75ce3a1f457f23fc65f07d073\r\n" \
      "Contact: <sip:50246380762@3.3.3.3;dtg=BETLUASGUAT>\r\n\r\n"

response = RSIP::Message.parse(raw)

response.status_code  # => 300
response.reason       # => "Redirect"
```

---

## Body Parsing

Both `SIPRequest` and `SIPResponse` expose a `parsed_body` method that returns an `RSIP::Message::Body` object (or `nil` when the message has no body).

```ruby
invite = RSIP::Message.parse(raw_invite_string)

pb = invite.parsed_body
pb.content        # => raw body string
pb.content_type   # => #<RSIP::Message::Body::MIMEType ...>
pb.content_type.full_type  # => "application/sdp"
pb.length         # => byte count of body

# Validate body byte length against the Content-Length header
cl_header = invite.headers_by_key("content-length").first
pb.validate_against_header(cl_header)  # => true / false
```

Per RFC 3261 Section 7.4.1, `parsed_body` defaults the content type to `application/sdp` when no `Content-Type` header is present in an INVITE request or a 200 OK response.

```ruby
# Returns nil when there is no body
invite_no_body = RSIP::Message.parse("INVITE sip:u@h SIP/2.0\r\n\r\n")
invite_no_body.parsed_body  # => nil
```

---

## SDP Parsing

`SIPRequest#sdp` returns an `RSIP::SDP` object wrapping the raw body, or `nil` when no body is present.

```ruby
invite = RSIP::Message.parse(raw_invite_string)

sdp = invite.sdp
sdp.media_types          # => ["audio"]
sdp.codecs_for_media("audio")  # => [0, 8, 101]   # RTP payload type integers
sdp.extract_codecs       # => [0, 8, 101]          # all codecs from all m= lines
sdp.connection_info      # => "192.0.2.1"          # session-level c= address
```

`RSIP::SDP` parses RFC 4566 `m=` and `c=` lines only -- it does not aim for full SDP spec compliance.

---

## Telecom Helpers

These methods are available on `SIPRequest` and target carrier-grade number portability and routing workflows.

```ruby
invite = RSIP::Message.parse(raw_invite_string)

# Automatic Number Identification -- checks P-Charge-Info, P-Preferred-Identity,
# P-Asserted-Identity, and From headers in that order
invite.ani              # => "4155550100"
invite.ani(/^1(\d+)$/)  # => custom regexp match

# Dial code from the Request-URI user part
invite.dialcode         # => "18005551234"

# Prefix extraction
invite.prefix           # => "1800"

# Number portability
invite.rn               # => "5550001"   (routing number, from URI params)
invite.npdi             # => "yes"       (number portability done indicator)
invite.npdi?            # => true
```

---

## Header Access

Headers are lazy-parsed -- raw values are stored and only structured when accessed via `parsed_value`.

```ruby
# Retrieve all headers matching a key (standard or compact form)
invite.headers_by_key("via")       # => [#<RSIP::Message::Header ...>, ...]
invite.headers_by_key("v")         # compact form -- same result

# Retrieve all SIP URIs from a header
invite.sip_uris_by_key("contact")  # => [#<RSIP::Message::SIPURI ...>]
```

---

## URI Handling

`RSIP::Message::SIPURI` parses `sip:`, `sips:`, and `tel:` URIs. Modification is immutable -- `regenerate` returns a new object.

```ruby
uri = invite.request_uri

uri.schema   # => "sip"
uri.user     # => #<RSIP::Message::SIPUser ...>
uri.host     # => "carrier.example.com"
uri.port     # => nil

# Build a modified copy without mutating the original
new_uri = uri.regenerate(
  :host => "proxy.example.com",
  :merge_params => { "rn" => "5550001", "npdi" => "yes" }
)
```

---

## Building Responses

`SIPRequest#build_sip_response` copies the standard base headers (To, From, Call-ID, CSeq, Via, Max-Forwards) into a new `SIPResponse`.

```ruby
response = invite.build_sip_response(200)
response = invite.build_sip_response(486, additional_headers, :reason => "Busy Here")
```

---

## Response Codes

`RSIP::ResponseCode` wraps a SIP status code integer and exposes RFC 3261 category semantics and predicates.

```ruby
rc = RSIP::ResponseCode.new(200)

rc.category      # => :success
rc.reason_phrase # => "OK"

rc.provisional?    # => false
rc.success?        # => true
rc.redirect?       # => false
rc.client_error?   # => false
rc.server_error?   # => false
rc.global_failure? # => false

# Proxy forking behavior (RFC 3261 Section 16.7)
rc.can_fork?       # => false   # 2xx terminates forking

# Dialog state effect (RFC 3261 Sections 12, 13.2)
rc.affects_dialog? # => true    # 1xx and 2xx affect dialog state

rc.to_i  # => 200
rc.to_s  # => "200"
```

The full static mapping of RFC 3261 codes to reason phrases is available at `RSIP::RESPONSE_CODES`.

---

## Dialog State Machine

`RSIP::Dialog` implements the RFC 3261 Section 12 dialog lifecycle. Dialogs are created from factory methods rather than `new`.

```ruby
# UAC side: create a dialog after sending an INVITE and receiving a response
dialog = RSIP::Dialog.from_uac(invite_request, response_1xx_or_2xx)

# UAS side: create a dialog upon receiving an INVITE
dialog = RSIP::Dialog.from_uas(invite_request, local_tag: "my-tag-abc")

# State predicates
dialog.early?       # => true  (1xx response)
dialog.confirmed?   # => false
dialog.terminated?  # => false

# Advance state
dialog.confirm!     # :early -> :confirmed (raises on wrong state)
dialog.terminate!   # any -> :terminated

# Dialog identifier (Call-ID:local-tag:remote-tag)
dialog.id           # => "abc-123@example.com:from-tag:to-tag"

# Validate a subsequent in-dialog request (raises SIPParserError on failure)
dialog.validate_in_dialog_request(bye_request)  # => true

# Compute routing for an outgoing in-dialog request (RFC 3261 Section 12.2.1.1)
routing = dialog.route_request(bye_request)
routing[:request_uri]  # => SIPURI to use as Request-URI
routing[:route_set]    # => Array of SIPURI Route headers to prepend
```

Attributes available on a dialog:

| Attribute | Description |
|---|---|
| `call_id` | Call-ID string |
| `local_tag` | Tag from the local UA's From/To header |
| `remote_tag` | Tag from the remote UA's To/From header |
| `state` | `:early`, `:confirmed`, or `:terminated` |
| `local_cseq` | Last CSeq sequence number sent by the local UA |
| `remote_cseq` | Last CSeq sequence number received from the remote UA |
| `route_set` | Ordered Array of SIPURI objects from Record-Route |
| `remote_target` | Contact SIPURI of the remote UA |

---

## DNS Resolution

### RSIP::Message::Resolver

`RSIP::Message::Resolver.resolve` implements RFC 3263 transport selection (NAPTR, SRV, A/AAAA).

```ruby
candidates = RSIP::Message::Resolver.resolve("sip:user@example.com")
# => [{ host: "sip1.example.com", port: 5060, transport: "udp" }, ...]

# Options:
RSIP::Message::Resolver.resolve(
  "sip:user@example.com",
  :supported_transports => [:udp, :tcp, :tls]
)
```

### RSIP::Resolver::SRVResolver

`RSIP::Resolver::SRVResolver` resolves SRV records following RFC 2782 priority and weight ordering.

```ruby
resolver = RSIP::Resolver::SRVResolver.new
results  = resolver.resolve_srv("_sip._tcp", "example.com")
# => [["sip1.example.com", 5060, 10, 20], ["sip2.example.com", 5060, 20, 10]]
# Format: [host, port, priority, weight], ordered by RFC 2782 rules
```

### RSIP::Resolver::TransportSelector

`RSIP::Resolver::TransportSelector` selects a transport and candidate server list for a URI per RFC 3263 Section 4.1.

```ruby
selector = RSIP::Resolver::TransportSelector.new
result   = selector.select_transport("sip:user@example.com", [:udp, :tcp])
# => { transport: "udp", port: 5060, servers: [{ host: "sip1.example.com", port: 5060 }, ...] }
```

### RSIP::Resolver::FailoverCache

`RSIP::Resolver::FailoverCache` tracks failed servers and excludes them from selection for a configurable TTL (RFC 3263 Section 5).

```ruby
cache = RSIP::Resolver::FailoverCache.new(:ttl => 30)

cache.mark_failure("sip1.example.com:5060", "timeout")
cache.available?("sip1.example.com:5060")  # => false (within TTL)

cache.get_next_server([
  ["sip1.example.com", 5060],
  ["sip2.example.com", 5060]
])
# => ["sip2.example.com", 5060]  (skips failed server)

cache.mark_success("sip1.example.com:5060")
cache.available?("sip1.example.com:5060")  # => true
```

---

## Grammar Validation

`RSIP::Grammar` provides a registry of named RFC 3261 / RFC 2234 ABNF rules backed by regular expressions.

```ruby
# Validate a value against a named grammar rule
RSIP::Grammar.validate(:sip_version, "SIP/2.0")  # => true
RSIP::Grammar.validate(:sip_version, "HTTP/1.1") # => false

# Look up a rule by name
rule = RSIP::Grammar.rule(:method)
rule.match?("INVITE")  # => true
rule.match?("FETCH")   # => false

# Full MatchData for capture groups
rule = RSIP::Grammar.rule(:sip_version)
rule.match("SIP/2.0")  # => #<MatchData ...>
```

All registered rules are available in `RSIP::Grammar::RULES`.

---

## Development

```bash
# Install dependencies
bundle install

# Run all tests
bundle exec rspec

# Run a single spec file
bundle exec rspec spec/lib/rsip/message/sip_request_spec.rb

# Run a single example by line number
bundle exec rspec spec/lib/rsip/message/sip_request_spec.rb:42

# Run performance benchmarks
ruby perf/bm.rb

# Build the gem
gem build rsip.gemspec

# Start the interactive console
bundle exec bin/console
```

---

## Interactive Console

`bin/console` starts a Pry-based REPL (falls back to IRB if Pry is unavailable) with the gem pre-loaded and several sample messages and helper methods ready to use.

```bash
bundle exec bin/console
```

**Pre-loaded variables:**

| Variable | Type | Description |
|---|---|---|
| `invite` | `SIPRequest` | INVITE with SDP body and telecom params (rn, npdi, ani, dialcode) |
| `compact` | `SIPRequest` | INVITE using compact header forms (f/t/v/m/i) |
| `redirect` | `SIPResponse` | 300 Redirect response |
| `INVITE_RAW` | `String` | Raw SIP string for the INVITE fixture |
| `COMPACT_RAW` | `String` | Raw SIP string for the compact-headers fixture |
| `REDIRECT_RAW` | `String` | Raw SIP string for the redirect fixture |

**Console helper methods:**

| Method | Description |
|---|---|
| `parse(str, **opts)` | Shortcut for `RSIP::Message.parse` |
| `sip_pp(msg)` | Pretty-print a `SIPRequest` or `SIPResponse` (headers, body, telecom fields) |
| `resolve(uri, **opts)` | Shortcut for `RSIP::Message::Resolver.resolve` |
| `response_codes` | Print the full SIP status code table grouped by class (1xx-6xx) |
| `help` | Re-print the welcome banner |

**Quick examples:**

```ruby
sip_pp invite                                         # pretty-print the sample INVITE
invite.request_uri.host                               # => "cp108.routengn.net"
invite.rn                                             # => "2123334545"
compact.headers_by_key("via").map(&:value)            # all Via values (compact + standard)
parse(REDIRECT_RAW)                                   # re-parse a raw SIP string
RSIP::ResponseCode.new(200).success?                  # => true
response_codes                                        # print the full status code table
```

---

## Contributing

1. Fork the repository and create a branch from `master`.
2. Add or update RSpec tests covering your change. All behavior changes must have test coverage.
3. Run the full test suite (`bundle exec rspec`) and confirm it passes.
4. Keep changes minimal and behavior-focused. Avoid style-only rewrites.
5. Open a pull request with a clear description of what changed and why.

See [CLAUDE.md](CLAUDE.md) for architecture guidance and [.github/instructions/rsip-ruby-conventions.instructions.md](.github/instructions/rsip-ruby-conventions.instructions.md) for the coding conventions used in this project.

---

## Documentation

| Document | Description |
|---|---|
| [CLAUDE.md](CLAUDE.md) | Architecture overview, key classes, design patterns, and common commands |
| [CHANGELOG.md](CHANGELOG.md) | Version history and release notes |
| [.github/instructions/rsip-ruby-conventions.instructions.md](.github/instructions/rsip-ruby-conventions.instructions.md) | Ruby style and SIP parsing conventions for contributors |
| [docs/rfc/rfc3261.txt](docs/rfc/rfc3261.txt) | RFC 3261 -- SIP core specification (reference) |
| [docs/rfc/rfc3263.txt](docs/rfc/rfc3263.txt) | RFC 3263 -- SIP server location (reference) |
| [spec/support/blueprints.rb](spec/support/blueprints.rb) | Realistic SIP message fixtures used throughout the test suite |
