# RSIP

RSIP is a Ruby gem for reading and building SIP (Session Initiation Protocol) messages.
It focuses on carrier traffic: compact headers, calling number (ANI), dial codes, and number
portability parameters (`rn`, `npdi`). Full RFC compliance is not a goal.

## Table of Contents

- [Installation](#installation)
- [Quick Start](#quick-start)
- [Documentation](#documentation)
- [Development and contributing](#development)

## Installation

Add `gem "rsip"` to your application's `Gemfile` and run `bundle install`, or install directly:

```shell
gem install rsip
```

### Usage Tiers (Parse-First)

| Tier | Load | Ruby | Use for |
| --- | --- | --- | --- |
| Core | `require "rsip"` | 3.0 or later | Parsing, message building, and protocol state |
| Optional agent | `require "rsip/agent"` | 3.3 or later | Transport and user-agent lifecycle |

The quick start uses only the core. For the agent, add the async gems to your application's
Gemfile as shown in [agent requirements](docs/agent.md#requirements). Loading the agent does not
start network I/O.

## Quick Start

Save this example as `parse_invite.rb` and run `ruby parse_invite.rb` (or
`bundle exec ruby parse_invite.rb` in an application using Bundler).

```ruby
require "rsip"

raw = "INVITE sip:18005551234@carrier.example.com SIP/2.0\r\n" \
      "Via: SIP/2.0/UDP 192.0.2.1:5060;branch=z9hG4bKabc\r\n" \
      "From: <sip:4155550100@pbx.example.com>;tag=abc123\r\n" \
      "To: <sip:18005551234@carrier.example.com>\r\n" \
      "Call-ID: abc-123@pbx.example.com\r\n" \
      "CSeq: 1 INVITE\r\n" \
      "Content-Length: 0\r\n\r\n"

message = RSIP::Message.parse(raw)
puts message.method           # INVITE
puts message.request_uri.host # carrier.example.com
puts message.call_id          # abc-123@pbx.example.com
```

The start line determines whether `parse` returns a request or response. Header values are
parsed on demand. To try building a reply, see
[`SIPRequest#build_sip_response`](docs/api_reference.md#building-responses).

## Documentation

Choose [a reading path](docs/README.md) or open the [API reference](docs/api_reference.md)
to look up classes, methods, and return values. For task-specific help, see the
[SIP extension guide](docs/extensions.md), [agent setup](docs/agent.md), or
[transport setup](docs/transport.md). The [RFC index](docs/rfc_index.md) tracks coverage and
known deviations, and the [changelog](CHANGELOG.md) records releases.

### API topics

| Topic | Reference |
| --- | --- |
| Parsing messages | [Requests](docs/api_reference.md#parsing-sip-requests), [responses](docs/api_reference.md#parsing-sip-responses), [parsing modes](docs/api_reference.md#parsing-modes) |
| Headers and bodies | [Headers](docs/api_reference.md#header-access), [bodies](docs/api_reference.md#body-parsing), [SDP](docs/api_reference.md#sdp-parsing) |
| URIs and telecom fields | [URI handling](docs/api_reference.md#uri-handling), [telecom helpers](docs/api_reference.md#telecom-helpers) |
| Message building | [Request helpers](docs/api_reference.md#request-helpers), [responses](docs/api_reference.md#building-responses), [extensions](docs/api_reference.md#sip-extensions) |
| Message serialization | [to_h export](docs/api_reference.md#to-h), [reconstruction](docs/api_reference.md#reconstructing-with-messagefrom_h) |
| SIP state | [Dialogs](docs/api_reference.md#dialog-state-machine), [registration](docs/api_reference.md#registration-and-outbound), [registrar](docs/api_reference.md#registrar), [transactions](docs/api_reference.md#transaction-state-machines) |
| Routing | [Proxy helpers](docs/api_reference.md#proxy-helpers), [DNS resolution](docs/api_reference.md#dns-resolution) |
| Packet and grammar utilities | [RTP and RTCP](docs/api_reference.md#rtp), [grammar validation](docs/api_reference.md#grammar-validation) |
| Authentication and identity | [Digest](docs/api_reference.md#digest-authentication), [STIR/SHAKEN](docs/api_reference.md#shakenstir), [security boundaries](docs/security.md) |
| Networking | [Agent tier](docs/api_reference.md#agent-tier), [transport classes](docs/api_reference.md#transport-layer) |

## Development

In a checkout, run:

```shell
bundle install
bundle exec rspec
bundle exec rspec spec/lib/rsip/message/sip_request_spec.rb
gem build rsip.gemspec
```

Append `:LINE` to a spec file path to run one example. For performance measurements, follow the
[benchmark guide](docs/benchmarking.md).

## Interactive Console

Run `bundle exec bin/console` in a checkout to inspect sample SIP messages.
See the [console reference](docs/api_reference.md#interactive-console) for available samples,
helper methods, and example commands.

## Contributing

1. Create a branch from `master`.
2. Add or update specs for behavior changes and run `bundle exec rspec`.
3. Open a pull request explaining what changed and why.

See [AGENTS.md](AGENTS.md) for project conventions and the
[architecture reference](docs/architecture_blueprint.md) for the code layout.
