# RSIP

A Ruby gem for parsing and building SIP (Session Initiation Protocol) messages, focused on practical real-world telecom use cases.

RSIP intentionally does not aim for full RFC compliance. It targets common carrier-grade needs: number portability (NPDI/RN), ANI extraction, dial code parsing, and routing-number lookups.

**Version:** 0.2.9 | **Author:** <klarrimore@icehook.com> | **Repo:** [github.com/icehook/rsip](https://github.com/icehook/rsip)

---

## Table of Contents

- [Installation](#installation)
- [Quick Start](#quick-start)
- [Parsing SIP Requests](#parsing-sip-requests)
- [Parsing SIP Responses](#parsing-sip-responses)
- [Telecom Helpers](#telecom-helpers)
- [Header Access](#header-access)
- [URI Handling](#uri-handling)
- [Building Responses](#building-responses)
- [Development](#development)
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
