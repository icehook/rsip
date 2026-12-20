# RSIP

A Ruby gem for parsing and building SIP (Session Initiation Protocol) messages, focused on practical
real-world telecom use cases.

RSIP intentionally does not aim for full RFC compliance. It targets common carrier-grade needs:
number portability (NPDI/RN), ANI extraction, dial code parsing, and routing-number lookups.

**Version:** 0.10.0 | **Author:** <klarrimore@icehook.com> | **Repo:**
[github.com/icehook/rsip](https://github.com/icehook/rsip)

---

## Table of Contents

- [Installation](#installation)
- [Quick Start](#quick-start)
- [Parsing SIP Requests](#parsing-sip-requests)
- [Parsing SIP Responses](#parsing-sip-responses)
- [Parsing Modes](#parsing-modes)
- [Body Parsing](#body-parsing)
- [SDP Parsing](#sdp-parsing)
- [Telecom Helpers](#telecom-helpers)
- [Header Access](#header-access)
- [URI Handling](#uri-handling)
- [Request Helpers](#request-helpers)
- [SIP Extensions](#sip-extensions)
- [RTP](#rtp)
- [Registration and Outbound](#registration-and-outbound)
- [MESSAGE Requests](#message-requests)
- [Building Responses](#building-responses)
- [Response Codes](#response-codes)
- [Dialog State Machine](#dialog-state-machine)
- [DNS Resolution](#dns-resolution)
- [Grammar Validation](#grammar-validation)
- [Digest Authentication](#digest-authentication)
- [SHAKEN/STIR](#shakenstir)
- [OPTIONS Handling](#options-handling)
- [Registrar](#registrar)
- [Proxy Helpers](#proxy-helpers)
- [Transaction State Machines](#transaction-state-machines)
- [Agent Tier](#agent-tier)
- [Transport Layer](#transport-layer)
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

```shell
gem install rsip
```

### Usage Tiers (Parse-First)

RSIP supports two explicit usage tiers in the same gem:

**1. Parse/messaging core (default):**

```ruby
require "rsip"
```

- Ruby: `>= 2.7`
- Focus: SIP parsing/building and protocol helpers
- No networking runtime required

**2. Optional agent tier (networking/UA):**

```ruby
require "rsip"
require "rsip/agent"
```

- Ruby: `>= 3.3`
- Additional dependencies: `async`, `async-websocket`, `io-event`
- Focus: transport, registration, outbound, and user-agent lifecycle

If you only need parsing or messaging helpers, use `require "rsip"` only.

Declare the async gems in the consuming application's Gemfile when using the agent tier;
they are optional dependencies, not core runtime dependencies. Loading the agent does not
open a socket or connect a transport sender. See the [agent guide](docs/agent.md) for that
integration boundary.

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

## Parsing Modes

RSIP offers three entry points that differ in how eagerly header values are computed.

### `RSIP::Message.parse` (lazy -- default)

Header values are stored as raw strings and only parsed into structured objects the first time
`parsed_value` is called on a header. This is the default and is the right choice for most use
cases.

```ruby
msg = RSIP::Message.parse(raw)
msg.method   # => "INVITE"  (first-line fields always available immediately)

# Header values are computed on first access
via = msg.headers_by_key("via").first
via.parsed?        # => false   (not yet parsed)
via.parsed_value   # triggers parse -- returns ParsedValue
via.parsed?        # => true
```

### `RSIP::Message.lazy_parse` (explicit lazy)

Identical to `parse`. Use this name to signal to readers that the caller intentionally avoids header
value access -- e.g. when inspecting only the method or raw header strings.

```ruby
msg = RSIP::Message.lazy_parse(raw)
msg.method   # => "INVITE"
```

### `RSIP::Message.deep_parse` (eager)

Parses the message and immediately forces every header value to be computed. All `parsed_value`
results and the request URI are materialized before the method returns. Use this when you will
access most or all headers, or when you need a full hash snapshot via `to_h`.

```ruby
msg = RSIP::Message.deep_parse(raw)
msg.fully_parsed?  # => true  (all headers pre-parsed)
```

### `#force_parse!`

Force-parse all headers on any existing message object. Returns `self`, so it can be chained.
Calling it more than once is safe.

```ruby
msg = RSIP::Message.parse(raw)
msg.force_parse!         # => msg (returns self)
msg.fully_parsed?        # => true
```

### `#fully_parsed?`

Returns `true` when every header in the message has had its `parsed_value` computed (either manually
or via `force_parse!`).

### `#to_h`

Returns a deep plain-Ruby hash of the entire message. All SIP URI objects are converted to hashes,
params stay as hashes, and integers stay as integers. Safe for JSON serialization or structured
logging. Calls `force_parse!` internally.

```ruby
h = RSIP::Message.parse(raw).to_h

h["type"]                          # => "request"
h["method"]                        # => "INVITE"
h["version"]                       # => "2.0"
h["request_uri"]["schema"]         # => "sip"
h["request_uri"]["host"]           # => "carrier.example.com"
h["request_uri"]["user"]["user"]   # => "18005551234"
h["headers"]["via"]["host"]        # => "proxy.example.com"
h["headers"]["via"]["params"]["branch"]  # => "z9hG4bKabc"
h["headers"]["cseq"]["seq"]        # => 1
h["headers"]["cseq"]["method"]     # => "INVITE"
h["headers"]["content-type"]["type"]    # => "application"
h["headers"]["content-type"]["subtype"] # => "sdp"
h["headers"]["max-forwards"]       # => 70
h["body"]                          # => raw body string or empty string
```

Headers that appear multiple times (Via in a multi-hop message, Contact, etc.) are represented as an
Array under their canonical lowercase key:

```ruby
h["headers"]["via"].length         # => 2 for a two-hop message
h["headers"]["via"].first["host"]  # => first hop host
```

For `SIPResponse`, the hash includes `"status_code"` and `"reason"` instead of `"method"` and
`"request_uri"`:

```ruby
h = RSIP::Message.parse(raw_response).to_h
h["type"]         # => "response"
h["status_code"]  # => 200
h["reason"]       # => "OK"
```

---

## Body Parsing

Both `SIPRequest` and `SIPResponse` expose a `parsed_body` method that returns an
`RSIP::Message::Body` object (or `nil` when the message has no body).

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

Per RFC 3261 Section 7.4.1, `parsed_body` defaults the content type to `application/sdp` when no
`Content-Type` header is present in an INVITE request or a 200 OK response.

```ruby
# Returns nil when there is no body
invite_no_body = RSIP::Message.parse("INVITE sip:u@h SIP/2.0\r\n\r\n")
invite_no_body.parsed_body  # => nil
```

---

## SDP Parsing

`SIPRequest#sdp` returns an `RSIP::SDP` object wrapping the raw body, or `nil` when no body is
present.

```ruby
invite = RSIP::Message.parse(raw_invite_string)

sdp = invite.sdp
sdp.media_types          # => ["audio"]
sdp.codecs_for_media("audio")  # => [0, 8, 101]   # RTP payload type integers
sdp.extract_codecs       # => [0, 8, 101]          # all codecs from all m= lines
sdp.connection_info      # => "192.0.2.1"          # session-level c= address
```

`RSIP::SDP` parses RFC 4566 `m=` and `c=` lines only -- it does not aim for full SDP spec
compliance.

---

## Telecom Helpers

These methods are available on `SIPRequest` and target carrier-grade number portability and routing
workflows.

`rn` returns the stored routing-number parameter. RSIP does not add a country code or normalize
it to E.164. URI parameters take precedence over user parameters.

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

Headers are lazy-parsed -- raw values are stored and only structured when accessed via
`parsed_value`.

```ruby
# Retrieve all headers matching a key (standard or compact form)
invite.headers_by_key("via")       # => [#<RSIP::Message::Header ...>, ...]
invite.headers_by_key("v")         # compact form -- same result

# Retrieve all SIP URIs from a header
invite.sip_uris_by_key("contact")  # => [#<RSIP::Message::SIPURI ...>]
```

**Via multi-hop expansion** -- when a single `Via:` line contains multiple comma-separated hops (RFC
3261 Section 7.3.1), each hop is expanded into its own `ViaHeader` object:

```ruby
# "Via: SIP/2.0/UDP proxy1.example.com;branch=X,SIP/2.0/UDP proxy2.example.com;branch=Y"
# is expanded to two separate ViaHeader objects
vias = invite.headers_by_key("via")   # => [via1, via2]
vias.first.parsed_value.object["host"]   # => "proxy1.example.com"
vias.last.parsed_value.object["host"]    # => "proxy2.example.com"
```

**Supported header classes.** Every RFC 3261 Section 20 header has a typed class, plus the extension
headers below. The registry lives in `RSIP::Message::Header::STANDARD_FORMAT` and `COMPACT_FORMAT`;
anything not in it parses as a `GenericHeader` with the raw value preserved.

```ruby
RSIP::Message::Header::STANDARD_FORMAT.keys.sort   # canonical names, lowercase
RSIP::Message::Header::COMPACT_FORMAT.keys.sort    # compact forms
```

Extension headers beyond RFC 3261 Section 20:

| Header | Class | RFC |
| --- | --- | --- |
| `Allow-Events` | `AllowEventsHeader` | 6665 |
| `Event` | `EventHeader` | 6665 |
| `Subscription-State` | `SubscriptionStateHeader` | 6665 |
| `Session-Expires` | `SessionExpiresHeader` | 4028 |
| `Min-SE` | `MinSEHeader` | 4028 |
| `RSeq` | `RSeqHeader` | 3262 |
| `RAck` | `RAckHeader` | 3262 |
| `Reason` | `ReasonHeader` | 3326 |
| `Privacy` | `PrivacyHeader` | 3323 |
| `Replaces` | `ReplacesHeader` | 3891 |
| `Refer-To` | `ReferToHeader` | 3515 |
| `Refer-Sub` | `ReferSubHeader` | 4488 |
| `History-Info` | `HistoryInfoHeader` | 7044 |
| `Diversion` | `DiversionHeader` | 5806 |
| `SIP-ETag`, `SIP-If-Match` | `SIPETagHeader`, `SIPIfMatchHeader` | 3903 |
| `Path` | `PathHeader` | 3327 |
| `Service-Route` | `ServiceRouteHeader` | 3608 |
| `Accept-Contact`, `Reject-Contact`, `Request-Disposition` | `AcceptContactHeader`, `RejectContactHeader`, `RequestDispositionHeader` | 3841 |
| `Resource-Priority` | `ResourcePriorityHeader` | 4412 |
| `Security-Client`, `Security-Server`, `Security-Verify` | `SecurityClientHeader`, `SecurityServerHeader`, `SecurityVerifyHeader` | 3329 |
| `P-Asserted-Identity`, `P-Preferred-Identity` | `PAssertedIdentityHeader`, `PPreferredIdentityHeader` | 3325 |
| `P-Charge-Info` | `PChargeInfoHeader` | 8496 |
| `Identity` | `IdentityHeader` | 8224 |

```ruby
se = invite.headers_by_key("session-expires").first
se.parsed_value.object["expires"]             # => 1800
se.parsed_value.object["params"]["refresher"] # => "uac"

ae = invite.headers_by_key("allow-events").first
ae.parsed_value.object  # => ["refer", "hold", "talk"]
```

Parameter parsing on any header value is available directly:

```ruby
RSIP::Message::Header.parse_parameter_string("expires=3600;q=0.8;lr")
# => { "expires" => "3600", "q" => "0.8", "lr" => "true" }
```

Valueless parameters normalize to the string `"true"`. An angle-bracketed URI is extracted whole, so
semicolons inside it are not mistaken for parameter delimiters.

---

## URI Handling

`RSIP::Message::SIPURI` parses `sip:`, `sips:`, and `tel:` URIs. Modification is immutable --
`regenerate` returns a new object.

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

`SIPUser#user_string`, `SIPUser#params_string`, `SIPURI#params_string`, and
`SIPURI#headers_string` percent-encode output by default, preserving SIP separators
such as `;` and `=`. Pass positional `false` to any of these methods for raw output.
`user.user` returns the raw username. For backward compatibility, `full` also keeps
the username raw when a URI is rebuilt; use `user_string` when interpolating it
into a Contact template.

Parsed components are decoded values. Pass those values to the serialization helpers once;
do not pre-escape them. `SIPURI#uri_encode` escapes the current `full` string, including literal
percent signs, so it is not idempotent on an already escaped string. Rebuilding a URI with
`regenerate` uses component values and does not add an extra encoding layer to its child strings.

```ruby
uri = RSIP::Message::Parser.parse_uri("sip:123%2350246380762@example.com;rn=2123334545")
uri.user.user_string         # => "123%2350246380762"
uri.user.user_string(false)  # => "123#50246380762"
uri.params_string           # => "rn=2123334545"
uri.params_string(false)    # => "rn=2123334545"
```

`SIPURI` also supports RFC 3261 Section 19.1.4 equality comparison.

```ruby
uri_a = RSIP::Message::Parser.parse_uri("sip:alice@example.com")
uri_b = RSIP::Message::Parser.parse_uri("SIP:alice@EXAMPLE.com:5060")

uri_a == uri_b                               # => true
RSIP::Message::SIPURI.equivalent?(uri_a, uri_b)  # => true
```

Parameters such as `transport`, `user`, `ttl`, `method`, and `maddr` affect equality when present;
unrelated parameters such as `lr` do not.

`SIPURI#to_h` and `SIPURI::SIPUser#to_h` return plain-Ruby hashes of all components, which is useful
for serialization or building `to_h` snapshots:

```ruby
uri.to_h
# => {
#   "schema"   => "sip",
#   "user"     => { "user" => "alice", "params" => {}, "full" => "alice" },
#   "password" => nil,
#   "host"     => "atlanta.com",
#   "port"     => 5060,
#   "params"   => { "transport" => "udp" },
#   "headers"  => {},
#   "full"     => "sip:alice@atlanta.com:5060;transport=udp"
# }
```

### tel: URIs

`Parser.parse_uri` returns an `RSIP::Message::TelURI` for a `tel:` scheme. It subclasses `SIPURI`
and adds RFC 3966 accessors.

```ruby
tel = RSIP::Message::Parser.parse_uri("tel:+12125551212;phone-context=+1;isub=99")

tel.phone_number   # => "+12125551212"
tel.phone_context  # => "+1"
tel.isub           # => "99"
tel.extension      # => nil
tel.tctx           # => nil      # RFC 4904 trunk context
tel.global?        # => true     # leading "+"
tel.local?         # => false
```

When the optional `phonelib` gem is present, validation and formatting are available too. Check
first: without it, these return `nil` or `false`.

```ruby
RSIP::Message::TelURI.phonelib_available?  # => true

tel.valid?                  # => true
tel.possible?               # => true
tel.to_e164                 # => "+12125551212"
tel.country                 # => "US"
tel.national_format         # => "(212) 555-1212"
tel.international_format    # => "+1 212-555-1212"
```

Equality follows RFC 3966 Section 6, so two `tel:` URIs that denote the same number compare equal
regardless of visual separators.

### Feature Tags

`SIPURI` exposes RFC 3841 feature tags. `ContactHeader` merges the `+` tags that trail the angle
brackets onto the parsed URI (RFC 3840 Section 9 carries them as Contact parameters, not URI
parameters), so they are reachable either way.

```ruby
# Contact: <sip:alice@192.0.2.1>;+sip.instance="<urn:uuid:f81d4fae>"
contact = invite.sip_uris_by_key("contact").first

contact.feature_tags              # => [:"+sip.instance"]
contact.feature_tag?("sip.instance")   # => true   # leading "+" optional
contact.feature_tag?("+sip.instance")  # => true
```

Tag names come back as symbols that keep the `+` prefix. Non-feature Contact parameters such as
`expires` and `q` are left alone.

### GRUU

RFC 5627 Globally Routable User Agent URIs are read off the same object. All four read Contact or
URI parameters; none of them mint a GRUU.

```ruby
uri.gruu?      # => true when "gr", "pub-gruu", or "temp-gruu" is present
uri.pub_gruu   # => the "pub-gruu" parameter value, or nil
uri.temp_gruu  # => the "temp-gruu" parameter value, or nil
uri.gruu_type  # => :pub, :temp, :gr, or nil (first match wins, in that order)

uri.sip_instance  # => "urn:uuid:f81d4fae"  (+sip.instance, angle brackets stripped)
uri.reg_id        # => 1                    (RFC 5626 reg-id, as an Integer)
```

```ruby
# "sip:alice@example.com;gr=urn:uuid:f81d4fae" carries only the gr parameter:
uri.gruu?      # => true
uri.gruu_type  # => :gr
uri.pub_gruu   # => nil
```

---

## Request Helpers

RSIP includes helper modules for generating secondary SIP requests from existing request or dialog
state.

### RSIP::Message::CancelHelper

`CancelHelper` builds a CANCEL from an original INVITE and can verify that a CANCEL matches the
INVITE it is intended to cancel.

```ruby
invite = RSIP::Message.parse(raw_invite_string)

cancel = RSIP::Message::CancelHelper.build_cancel(invite)
cancel.method  # => "CANCEL"

RSIP::Message::CancelHelper.matches_invite?(cancel, invite)
# => true
```

### RSIP::Message::ByeHelper

`ByeHelper` builds an in-dialog BYE from `RSIP::Dialog` state.

```ruby
dialog = RSIP::Dialog.from_uac(invite, ok_response)
bye = RSIP::Message::ByeHelper.build_bye(dialog)

bye.method  # => "BYE"
```

---

## SIP Extensions

Beyond CANCEL, BYE, MESSAGE, and OPTIONS, RSIP ships builders and readers for the extension
methods and headers that carrier and PBX traffic depends on. All of them load with
`require "rsip"`.

| Module | RFC | What it does |
| --- | --- | --- |
| `RSIP::Message::PrackHelper` | 3262 | Detect a reliable provisional and build the PRACK for it |
| `RSIP::Message::ReferHelper` | 3515 | Build a REFER, read `Refer-To` |
| `RSIP::Message::ReferSubHelper` | 4488 | Emit and detect `Refer-Sub: false` |
| `RSIP::Message::ReplacesHelper` | 3891 | Build and parse `Replaces` for attended transfer and call pickup |
| `RSIP::Message::UpdateHelper` | 3311 | Build an UPDATE, with or without an SDP body |
| `RSIP::Message::SubscribeNotifyHelper` | 6665 | Build SUBSCRIBE and NOTIFY, read `Event` and `Subscription-State` |
| `RSIP::Message::SessionTimerHelper` | 4028 | `Session-Expires` and `Min-SE` headers, refresher election |
| `RSIP::Message::ReasonHelper` | 3326 | Q.850 and SIP cause codes on BYE and CANCEL |
| `RSIP::Message::PrivacyHelper` | 3323 | Read and write `Privacy` tokens |
| `RSIP::Message::PrivacyService` | 3323 | Apply the privacy functions and return the sanitized message |
| `RSIP::Message::InfoHelper` | 2976 | Build INFO with an optional body |
| `RSIP::Message::InfoHandler` | 2976 | 200, 415, or 481 for an inbound INFO |
| `RSIP::Message::DiversionHelper` | 5806 | Read and append `Diversion` entries |
| `RSIP::Message::HistoryInfoHelper` | 7044 | Read `History-Info` entries and their index parameters |
| `RSIP::Message::EarlyMediaHelper` | 5009 | `P-Early-Media` directions, gating, and media-line mapping |
| `RSIP::Message::ChargeInfoHelper` | 8496 | `P-Charge-Info` URI plus the gateway and application-server gates |
| `RSIP::Message::SecurityAgreementHelper` | 3329 | `Security-Client`, `Security-Server`, and `Security-Verify` negotiation |
| `RSIP::Message::TrustedIdentityHelper` | 3325 | `P-Asserted-Identity` validation and trust gates |
| `RSIP::Message::ResourcePriorityHelper` | 4412 | Namespace validation and the mandatory 417 |
| `RSIP::Message::CallerPreferences` | 3840, 3841 | `Accept-Contact` and `Reject-Contact` matching and scoring |
| `RSIP::Message::ContentLanguageHelper` | 3066 | `Content-Language` tag validation |
| `RSIP::Publication` | 3903 | Pure PUBLISH state machine with entity-tag tracking |
| `RSIP::Subscription` | 6665 | Pure event subscription state machine |
| `RSIP::ReferSubscription` | 3515, 4488 | Pure implicit REFER subscription lifecycle |

```ruby
# Build a REFER that transfers Bob to Carol, with no implicit subscription.
extra = []
RSIP::Message::ReferSubHelper.suppress_subscription(extra)

refer = RSIP::Message::ReferHelper.build_refer(
  "sip:bob@example.com",
  :refer_to_uri       => "sip:carol@example.com",
  :from               => "<sip:alice@example.com>;tag=a1",
  :to                 => "<sip:bob@example.com>;tag=b1",
  :call_id            => "c1@example.com",
  :cseq               => 3,
  :additional_headers => extra
)

# Why did the far end hang up?
RSIP::Message::ReasonHelper.q850_cause(bye)   # => 16
RSIP::Message::ReasonHelper.reason_text(bye)  # => "Normal Clearing"
```

See **[docs/extensions.md](docs/extensions.md)** for the full guide with worked examples for each.

---

## RTP

`RSIP::RTP` parses and serializes the RFC 3550 fixed header, exposes the RFC 3551 static payload
type table, and models RTCP packets. It is a packet codec, not a media stack: there is no jitter
buffer, no session management, and no scheduling.

```ruby
packet = RSIP::RTP::Packet.new(
  :payload_type    => 0,
  :sequence_number => 1,
  :timestamp       => 160,
  :ssrc            => 0xdeadbeef,
  :payload         => audio_bytes
)

bytes  = packet.serialize
parsed = RSIP::RTP::Packet.parse(bytes)

parsed.payload_type     # => 0
parsed.sequence_number  # => 1
parsed.ssrc             # => 3735928559
```

Payload type lookup pairs with `SDP#extract_codecs`:

```ruby
RSIP::RTP::PayloadType.lookup(0)
# => { :name => "PCMU", :clock_rate => 8000, :channels => 1, :media => "audio" }

RSIP::RTP::PayloadType.audio?(0)   # => true
RSIP::RTP::PayloadType.video?(0)   # => false

invite.sdp.extract_codecs.map { |pt| RSIP::RTP::PayloadType.lookup(pt) }
```

RTCP packets parse through `RSIP::RTP::RTCP::Packet.parse`, with `RSIP::RTP::RTCP::PACKET_TYPES`
and `SDES_TYPES` as the name tables.

`RSIP::RTP::TelephoneEvent` handles the four-byte RFC 4733 payload carried inside a packet
(DTMF digits and other named tones). The field writers enforce each range, because the second
byte shares the E bit with the volume, so an out-of-range value would spill into its neighbour.

```ruby
event = RSIP::RTP::TelephoneEvent.new(:event => 5, :duration => 1600, :end_bit => true)

event.serialize.unpack1("H*")                    # => "05800640"

codec = RSIP::RTP::TelephoneEvent.parse(event.serialize)
codec.end?                                       # => true
codec.duration                                   # => 1600
```

---

## Registration and Outbound

`RSIP::Registration::Client`, `RSIP::RegistrationSet`, and `RSIP::Outbound` implement the REGISTER
lifecycle (RFC 3261 Section 10) and client-initiated connections (RFC 5626) as pure objects. They
load with `require "rsip"` and perform no I/O. Registration-client event methods return a
`Result` whose actions you execute. Registration sets, flows, and keep-alive objects expose
their own state and action APIs.

```ruby
client = RSIP::Registration::Client.new(
  :register_uri => "sip:example.com",
  :username  => "alice",
  :password  => "secret"
)

result = client.register
result.state    # => :registering
result.actions  # => [{ :type => :send_register, :expires => 3600, ... }]

client.receive_response(registrar_200_ok)
client.registered?  # => true
```

See [the registration client guide](docs/agent.md#registration-client-rfc-3261-section-10)
for authorization action fields and snapshot migration, and [the Agent guide](docs/agent.md)
for the registration set, flow tokens, and keep-alive.

---

## MESSAGE Requests

`RSIP::Message::MessageHelper` builds SIP MESSAGE requests (RFC 3428 Section 4). It is included in
the default `require "rsip"` load.

```ruby
request = RSIP::Message::MessageHelper.build_message(
  "sip:bob@example.com",
  :body     => "hello",
  :from     => "<sip:alice@example.com>;tag=a1",
  :to       => "<sip:bob@example.com>",
  :call_id  => "msg-123@example.com",
  :cseq     => 1
)

request.method   # => "MESSAGE"
request.body     # => "hello"
```

`build` is an alias for `build_message`.

**Parameters:**

| Parameter | Type | Default | Description |
| --- | --- | --- | --- |
| `target_uri` | String / SIPURI | required | Request-URI |
| `:body` | String | required | Message body |
| `:from` | String | required | From header value |
| `:to` | String | required | To header value |
| `:call_id` | String | required | Call-ID value |
| `:cseq` | Integer | required | CSeq sequence number |
| `:via` | String / nil | nil | Via value (without `"Via: "` prefix) |
| `:content_type` | String / nil | `"text/plain"` | Content-Type value |
| `:max_forwards` | Integer | 70 | Max-Forwards value |
| `:additional_headers` | Array | `[]` | Extra header objects to append |

**Custom Content-Type:**

```ruby
request = RSIP::Message::MessageHelper.build_message(
  "sip:bob@example.com",
  :body         => '{"text":"hi"}',
  :from         => "<sip:alice@example.com>;tag=a1",
  :to           => "<sip:bob@example.com>",
  :call_id      => "msg-124@example.com",
  :cseq         => 2,
  :content_type => "application/json"
)
```

**With extra headers:**

```ruby
trace = RSIP::Message::Header.parse_line("X-Trace-ID: abc123")
request = RSIP::Message::MessageHelper.build_message(
  "sip:bob@example.com",
  :body               => "ping",
  :from               => "<sip:alice@example.com>;tag=a1",
  :to                 => "<sip:bob@example.com>",
  :call_id            => "msg-125@example.com",
  :cseq               => 3,
  :additional_headers => [trace]
)
```

`Content-Length` is always computed from the body's byte size.

---

## Building Responses

`SIPRequest#build_sip_response` copies the standard base headers (To, From, Call-ID, CSeq, Via,
Max-Forwards) into a new `SIPResponse`.

```ruby
response = invite.build_sip_response(200)
response = invite.build_sip_response(486, additional_headers, :reason => "Busy Here")
```

---

## Response Codes

`RSIP::ResponseCode` wraps a SIP status code integer and exposes RFC 3261 category semantics and
predicates.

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

`RSIP::Dialog` implements the RFC 3261 Section 12 dialog lifecycle. Dialogs are created from factory
methods rather than `new`.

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
| --- | --- |
| `call_id` | Call-ID string |
| `local_tag` | Tag from the local UA's From/To header |
| `remote_tag` | Tag from the remote UA's To/From header |
| `state` | `:early`, `:confirmed`, or `:terminated` |
| `local_cseq` | Last CSeq sequence number sent by the local UA |
| `remote_cseq` | Last CSeq sequence number received from the remote UA |
| `route_set` | Ordered Array of SIPURI objects from Record-Route |
| `remote_target` | Contact SIPURI of the remote UA |
| `local_uri` | AOR SIPURI of the local UA (without tag) |
| `remote_uri` | AOR SIPURI of the remote UA (without tag) |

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

`RSIP::Resolver::TransportSelector` selects a transport and candidate server list for a URI per RFC
3263 Section 4.1.

```ruby
selector = RSIP::Resolver::TransportSelector.new
result   = selector.select_transport("sip:user@example.com", [:udp, :tcp])
# => { transport: "udp", port: 5060, servers: [{ host: "sip1.example.com", port: 5060 }, ...] }
```

### RSIP::Resolver::FailoverCache

`RSIP::Resolver::FailoverCache` tracks failed servers and excludes them from selection for a
configurable TTL (RFC 3263 Section 5).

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

`RSIP::Grammar` provides a registry of named RFC 3261 / RFC 2234 ABNF rules backed by regular
expressions.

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

## Digest Authentication

`RSIP::Auth::DigestChallenge` generates server-side Digest challenges and validates nonces per RFC
3261 Section 22.2, RFC 7616, and RFC 8760. `RSIP::Auth::DigestResponse` computes client-side
credentials.

Supported algorithms: `MD5` and `MD5-sess` (RFC 7616), `SHA-256` / `SHA-256-sess` and `SHA-512-256`
/ `SHA-512-256-sess` (RFC 8760). `MD5` is the default because it is what most deployed proxies still
challenge with; pass `algorithm:` to ask for better.

### Generating a Challenge (UAS / Proxy)

```ruby
# Generate WWW-Authenticate or Proxy-Authenticate header parameters
params = RSIP::Auth::DigestChallenge.generate(realm: "sip.example.com")
# => { "realm" => "sip.example.com", "nonce" => "...", "algorithm" => "MD5", "qop" => "auth" }

# RFC 8760: challenge with SHA-256 instead
params = RSIP::Auth::DigestChallenge.generate(realm: "sip.example.com", algorithm: "SHA-256")

header_value = RSIP::Auth::DigestChallenge.build_header(params)
# => 'Digest realm="sip.example.com", nonce="...", algorithm=MD5, qop="auth"'

# Validate that a nonce the UAS issued is still fresh (default: 300 s window)
RSIP::Auth::DigestChallenge.valid_nonce?(params["nonce"])               # => true
RSIP::Auth::DigestChallenge.valid_nonce?(params["nonce"], max_age_seconds: 60)

# Generate a stale challenge (nonce expired, credentials otherwise valid)
stale_params = RSIP::Auth::DigestChallenge.stale_challenge(realm: "sip.example.com")
```

For `Proxy-Authenticate`, pass `header_name: "Proxy-Authenticate"` to `build_header`.

### Computing a Response (UAC)

```ruby
challenge = { "realm" => "sip.example.com", "nonce" => "abc123", "qop" => "auth" }

params = RSIP::Auth::DigestResponse.compute(
  challenge: challenge,
  username:  "alice",
  password:  "secret",
  method:    "REGISTER",
  uri:       "sip:sip.example.com"
)

header_value = RSIP::Auth::DigestResponse.build_header(params)
# => 'Digest username="alice", realm="sip.example.com", nonce="abc123", ...'

# For Proxy-Authorization:
header_value = RSIP::Auth::DigestResponse.build_header(params, proxy: true)
```

---

## SHAKEN/STIR

RSIP provides STIR/SHAKEN signing, verification, and certificate-validation helpers for
RFC 8224/8225/8226/8588. Trust anchors, SPC authorization, and call disposition are application
policy.
The implementation is split into a **network-free core** and an optional **Agent tier** for
credential retrieval.

### Core (`require "rsip"`)

`RSIP::Auth::Identity::Passport` -- build and verify PASSporT tokens:

```ruby
key = OpenSSL::PKey::EC.generate("prime256v1")

# Sign a SHAKEN PASSporT
token = RSIP::Auth::Identity::Passport.sign(
  orig: "12125551212",
  dest: "12125551213",
  private_key_pem: key.to_pem,
  x5u: "https://certs.example.com/cert.pem",
  profile: :shaken,
  attest: "A",
  origid: "550e8400-e29b-41d4-a716-446655440000"
)

# Verify
result = RSIP::Auth::Identity::Passport.verify(
  token: token,
  public_key: key,
  iat_leeway: 60
)
result.valid  # => true
result.code   # => "verified"
```

This example verifies with a locally generated key; it does not establish a certificate trust
chain. `Passport.decode` only decodes a token and must not be treated as authentication.
`Passport.verify` requires a supported public key and checks the signature before accepting claims.

`RSIP::Auth::Identity::AuthenticationService` -- sign SIP requests:

```ruby
signed = RSIP::Auth::Identity::AuthenticationService.sign(
  request,
  private_key_pem: key.to_pem,
  certificate_url: "https://certs.example.com/cert.pem",
  profile: :shaken,
  attest: "A",
  origid: "550e8400-e29b-41d4-a716-446655440000"
)
# Returns a new SIPRequest with the Identity header
```

`RSIP::Auth::Identity::VerificationService` -- verify requests against a certificate chain:

```ruby
result = RSIP::Auth::Identity::VerificationService.verify(
  request,
  certificate_chain_pem: pem_chain,
  trust_store: OpenSSL::X509::Store.new,
  revocation: revocation_status  # nil -> hard-fail (437 on unknown)
)
result.valid        # true/false
result.code         # machine-readable code
result.status_code  # SIP response code (428/436/437/438)
```

`RSIP::Auth::Identity::CertificateValidator` -- validate X.509 chain, TNAuthList, and revocation:

```ruby
result = RSIP::Auth::Identity::CertificateValidator.validate(
  chain_pem: pem_chain,
  trust_store: trust_anchors,
  identity: { "tn" => "12125551212" },
  now: Time.now
)
```

The certificate examples require application-supplied PEM data, trust anchors, and revocation
status. An empty trust store is not a trusted chain. Network retrieval in the agent examples
also needs a reachable HTTPS endpoint; the example hostnames are placeholders.

`RSIP::Auth::ShakenStir` -- backward-compatible delegation to the new identity module (see
`RSIP::Auth::Identity::Passport` for new code).

### Agent Tier (`require "rsip/agent"`)

`RSIP::Agent::Identity::CredentialFetcher` -- retrieve certificate chains and revocation status
from x5u URLs with SSRF protection:

```ruby
fetcher = RSIP::Agent::Identity::CredentialFetcher.new(
  allowed_private_hosts: ["certs.internal.example.com"],
  open_timeout: 3,
  read_timeout: 5,
  max_bytes: 1_048_576,
  cache_ttl: 300,
  revocation_policy: :hard_fail
)

bundle = fetcher.fetch("https://certs.example.com/cert.pem")
bundle.certificate_chain_pem  # => PEM string
bundle.revocation_status      # => RevocationStatus (good/revoked/unknown)
```

`RSIP::Agent::Identity::VerificationService` -- orchestrates fetch + verify:

```ruby
config = RSIP::Agent::Configuration.build do |c|
  c.sip do |sip|
    sip.aor = "sip:alice@example.com"
    sip.outbound_proxy = "sip:proxy.example.com"
    sip.credentials = { "username" => "alice", "password" => "example-password" }
  end
  c.identity do |id|
    id.allowed_private_hosts = ["certs.internal.example.com"]
    id.open_timeout = 3
    id.revocation_policy = :soft_fail
  end
end

fetcher = RSIP::Agent::Identity::CredentialFetcher.new(
  allowed_private_hosts: config.identity.allowed_private_hosts,
  revocation_policy: config.identity.revocation_policy
)

verifier = RSIP::Agent::Identity::VerificationService.new(
  fetcher: fetcher,
  trust_store: store
)

result = verifier.verify(request)
```

### Result Codes

| Code | Description | SIP Status |
| ------ | ------------- | ------------ |
| `verified` | All checks passed | -- |
| `missing_identity` | No Identity header | 428 |
| `bad_identity_info` | Credential/URL failure | 436 |
| `unsupported_certificate` | Certificate chain/validation failure | 437 |
| `invalid_identity_header` | Malformed header, stale iat, signature failure, SIP claim mismatch | 438 |

Revocation defaults to `:hard_fail`. Set `revocation_policy: :soft_fail`
or `:disabled` explicitly to change behavior. Downstream call disposition remains
application policy -- RSIP does not automatically reject or route calls.

---

## OPTIONS Handling

`RSIP::Message::OptionsHandler` builds RFC 3261 Section 11 capability responses for OPTIONS
requests.

```ruby
options_request = RSIP::Message.parse(raw_options_string)

response = RSIP::Message::OptionsHandler.build_response(
  options_request,
  capabilities: {
    :allow => %w[INVITE ACK BYE CANCEL OPTIONS REGISTER],
    :supported => %w[timer path],
    :contact => "<sip:proxy.example.com>"
  }
)

response.status_code  # => 200
```

---

## Registrar

`RSIP::Registrar` provides an in-memory RFC 3261 Section 10 registrar suitable for tests,
prototypes, and pure-logic call flows.

```ruby
registrar = RSIP::Registrar.new

response = registrar.process_register(register_request)
response.status_code  # => 200

registrar.lookup("sip:alice@atlanta.com")
# => [{ :contact => "sip:alice@pc33.atlanta.com", ... }]
```

It supports:

- normal contact registration with `Expires` handling
- wildcard `Contact: *` removal with `Expires: 0`
- current binding lookup via `lookup`
- `423 Interval Too Brief` responses with `Min-Expires`

---

## Proxy Helpers

### RSIP::Proxy::ViaHelper

RFC 3261 Section 16 Via header manipulation. All methods treat input as immutable and return new
objects.

```ruby
# Add a Via header to an outgoing request (RFC 3261 s.16.6 step 8)
forwarded = RSIP::Proxy::ViaHelper.add_via(
  request,
  sent_by:   "proxy.example.com:5060",
  transport: "UDP"   # default
)

# Remove the top Via before forwarding a response upstream (RFC 3261 s.16.7 step 4)
trimmed_response = RSIP::Proxy::ViaHelper.remove_top_via(response)

# Validate the top Via sent-by on an incoming response (RFC 3261 s.16.7 step 3)
RSIP::Proxy::ViaHelper.validate_top_via(response, "proxy.example.com:5060")
# => true / raises SIPParserError on mismatch

# Decrement Max-Forwards (RFC 3261 s.16.4) -- raises SIPError if 0 or header absent
new_value = RSIP::Proxy::ViaHelper.decrement_max_forwards(request)  # => Integer
```

### RSIP::Proxy::StatelessForwarder

Stateless proxy request-forwarding per RFC 3261 Section 16.4 / 16.6. All operations return new
objects; none mutate their input.

```ruby
# Prepare a request for forwarding: decrements Max-Forwards, adds Via, sets Request-URI
forwarded = RSIP::Proxy::StatelessForwarder.forward(
  request,
  next_hop_uri: "sip:nexthop.example.com",
  sent_by:      "proxy.example.com:5060",
  transport:    "UDP"   # default
)

# Add a Record-Route header so the proxy stays on the signalling path (RFC 3261 s.16.6)
with_rr = RSIP::Proxy::StatelessForwarder.add_record_route(
  forwarded,
  proxy_uri: "sip:proxy.example.com;lr"   # lr parameter required for loose routing
)
```

### Stateful Proxy Helpers

RSIP also includes pure helpers for stateful proxy flows.

```ruby
context = RSIP::Proxy::ResponseContext.new(invite_request, target_count: 2)

context.add_response(trying_response, branch: "z9hG4bK-a")
context.add_response(busy_response, branch: "z9hG4bK-a")
context.add_response(timeout_response, branch: "z9hG4bK-b")

context.best_final  # => best final response to forward upstream
```

```ruby
targets = RSIP::Proxy::TargetResolver.determine_targets(
  invite_request,
  location_service: ->(uri) { registrar.lookup(uri).map { |binding| binding[:contact] } }
)
```

```ruby
cancels = RSIP::Proxy::CancelGenerator.generate_cancels(
  context,
  forwarded_requests: forwarded_requests
)
```

---

## Transaction State Machines

RSIP provides pure RFC 3261 Section 17 transaction state machines. "Pure" means no threads, no I/O,
and no timers are fired internally. Every state-transition method returns a `Result` struct carrying
the new `:state` and an `:actions` array the caller must execute.

### RSIP::Transaction::Layer

A registry that creates and looks up active transactions by their RFC 3261 transaction ID (Via
branch + CSeq method).

```ruby
layer = RSIP::Transaction::Layer.new

# Create a client transaction for an outgoing request
txn = layer.create_client(request, transport: :udp)

# Create a server transaction for an incoming request
txn = layer.create_server(invite_request, transport: :udp)

# Match an incoming response to its client transaction
txn = layer.match_client(response)   # => InviteClient / NonInviteClient / nil

# Match an incoming request to its server transaction (retransmission detection)
txn = layer.match_server(request)    # => InviteServer / NonInviteServer / nil

# Remove a terminated transaction
layer.remove(txn.transaction_id)

layer.active_count    # => Integer
layer.transaction_ids # => Array of String
```

### RSIP::Transaction::InviteServer

RFC 3261 Section 17.2.1 INVITE server transaction.

```ruby
txn = RSIP::Transaction::InviteServer.new(invite_request, transport: :udp)

# Always process construction_result first -- contains the automatic 100 Trying action
result = txn.construction_result
result.state    # => :proceeding
result.actions  # => [{ type: :send_provisional, code: 100 }]

# Ring the caller
result = txn.send_response(response_180)

# Send a final response
result = txn.send_response(response_486)
result.state    # => :completed

# Absorb the ACK
result = txn.receive_request(ack)
result.state    # => :confirmed

# Fire Timer I when it expires
result = txn.timer_fired(:timer_i)
result.state    # => :terminated
```

### RSIP::Transaction::InviteClient

RFC 3261 Section 17.1.1 INVITE client transaction.

```ruby
txn = RSIP::Transaction::InviteClient.new(invite_request, transport: :udp)

# Schedule the timers the machine returns at construction
txn.initial_timers.each { |t| my_event_loop.schedule(t) }

# Deliver a response
result = txn.receive_response(response_180)

result = txn.receive_response(response_200)
result.state    # => :terminated   (2xx bypasses the FSM per RFC 3261 s.17.1.1.2)

# Fire a retransmit or timeout timer
result = txn.timer_fired(:timer_a)
```

### RSIP::Transaction::NonInviteServer

RFC 3261 Section 17.2.2 non-INVITE server transaction.

```ruby
txn = RSIP::Transaction::NonInviteServer.new(request, transport: :udp)

result = txn.send_response(response_200)
result.state    # => :completed

result = txn.timer_fired(:timer_j)
result.state    # => :terminated
```

### RSIP::Transaction::NonInviteClient

RFC 3261 Section 17.1.2 non-INVITE client transaction.

```ruby
txn = RSIP::Transaction::NonInviteClient.new(request, transport: :udp)

txn.initial_timers.each { |t| my_event_loop.schedule(t) }

result = txn.receive_response(response_200)
result.state    # => :completed

result = txn.timer_fired(:timer_k)
result.state    # => :terminated
```

### Timer Constants

All RFC 3261 Appendix A timer values (in milliseconds) are available as constants:

```ruby
RSIP::Transaction::Timers::T1        # => 500   ms  (RTT estimate)
RSIP::Transaction::Timers::T2        # => 4000  ms  (max retransmit interval)
RSIP::Transaction::Timers::T4        # => 5000  ms  (max message lifetime)
RSIP::Transaction::Timers::TIMER_B   # => 32000 ms  (INVITE client timeout)
RSIP::Transaction::Timers::TIMER_F   # => 32000 ms  (non-INVITE client timeout)
RSIP::Transaction::Timers::TIMER_H   # => 32000 ms  (wait for ACK)
```

---

## Agent Tier

`require "rsip/agent"` activates the networking transport layer. It requires Ruby >= 3.3 and the
async gem family.

```ruby
require "rsip"
require "rsip/agent"
```

This loads `RSIP::Transport::Manager`, `RSIP::Transport::UDP`, `RSIP::Transport::TCP`, and
`RSIP::Transport::WebSocket`. `RSIP::Transport::TLS` and `RSIP::Transport::SCTP` are not loaded by
it; require those files directly. If any of the async gems (`async`, `async-websocket`) are absent,
a descriptive `LoadError` is raised immediately.

**Required gems for the agent tier:**

```ruby
gem "async",           "~> 2.0"
gem "async-websocket", "~> 0.26"
gem "io-event",        "~> 1.0"
```

`async-io` is deliberately not among them. It was folded into `async` 2.x, and `async-io` 1.43 still
requires the `async/wrapper` file that `async` 2.x removed, so declaring both made `require
"rsip/agent"` raise `LoadError`. Only `RSIP::Transport::WebSocket` touches async at all, through
`Async::WebSocket::Client`.

---

## Transport Layer

The transport layer provides low-level send/receive primitives for UDP, TCP, TLS, SCTP, and
WebSocket. `require "rsip/agent"` loads UDP, TCP, WebSocket, and Manager; TLS and SCTP need `require
"rsip/transport/tls"` and `require "rsip/transport/sctp"`. They are plain Ruby objects with no
threading or event loop dependency, so you supply the I/O runtime (Async, for example). Only
WebSocket needs the async gems at all.

See [docs/transport.md](docs/transport.md) for TLS contexts, SCTP fallback, connection pooling, and
troubleshooting.

### RSIP::Transport::UDP

Wraps a UDP socket. Raises `MessageTooLargeError` when the payload exceeds the configured MTU
(default 1300 bytes).

```ruby
udp = RSIP::Transport::UDP.new("0.0.0.0", 5060)

udp.send_datagram("MESSAGE sip:bob@example.com SIP/2.0\r\n...", "203.0.113.1", 5060)

result = udp.receive_datagram
result[:data]  # => raw SIP string
result[:host]  # => sender IP
result[:port]  # => sender port

udp.local_address  # => { host: "0.0.0.0", port: 5060 }
udp.close
```

### RSIP::Transport::TCP

Manages a pool of persistent TCP connections. Buffers incoming bytes and extracts complete SIP
messages using `Content-Length` framing (RFC 3261 Section 18.4).

```ruby
tcp = RSIP::Transport::TCP.new

# Send -- opens a connection if one is not already cached
socket = tcp.send_message(raw_sip_string, "203.0.113.1", 5060)

# Receive a complete SIP message from an open socket
raw = tcp.receive_message(socket)
RSIP::Message.parse(raw)

tcp.close_connection("203.0.113.1", 5060)
tcp.close_all
```

You can inject a custom connector for testing or async I/O:

```ruby
tcp = RSIP::Transport::TCP.new(
  :connector => ->(host, port) { MyAsyncSocket.connect(host, port) }
)
```

### RSIP::Transport::WebSocket

Wraps a WebSocket client connection. By default uses `Async::WebSocket::Client` from the
`async-websocket` gem.

```ruby
ws = RSIP::Transport::WebSocket.new("wss://sip.example.com")

ws.connect
ws.send_message(raw_sip_string)
frame = ws.receive_message

ws.connected?   # => true / false
ws.close
```

Inject a custom client factory for testing:

```ruby
ws = RSIP::Transport::WebSocket.new(nil, :client_factory => ->(url) { FakeWSClient.new(url) })
```

### RSIP::Transport::Manager

Selects the appropriate transport for an outgoing request, stamps a Via header via
`RSIP::Proxy::ViaHelper`, dispatches the message, and optionally matches inbound messages to active
transactions.

```ruby
require "rsip/agent"

manager = RSIP::Transport::Manager.new(
  { :udp => RSIP::Transport::UDP.new("0.0.0.0", 5060),
    :tcp => RSIP::Transport::TCP.new },
  :sent_by    => "proxy.example.com:5060",
  :max_udp_bytes => 1300
)

# Outbound -- transport is selected automatically (udp for small, tcp for large)
result = manager.send_request(invite_request, :host => "203.0.113.1", :port => 5060)
result[:transport]  # => :udp or :tcp
result[:request]    # => stamped SIPRequest (with Via added)

# Force a specific transport
manager.send_request(invite_request, :transport => :tcp)

# Inbound -- parse raw bytes, stamp received/rport on Via, match transaction
inbound = manager.receive_inbound(raw_bytes, :source_host => "203.0.113.1", :source_port => 5060)
inbound[:message]      # => SIPRequest or SIPResponse
inbound[:transaction]  # => matched transaction object or nil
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

# Run performance benchmarks (fixed workloads; see docs/benchmarking.md)
bundle exec ruby perf/bm.rb

# Build the gem
gem build rsip.gemspec

# Start the interactive console
bundle exec bin/console
```

---

## Interactive Console

`bin/console` starts a Pry-based REPL (falls back to IRB if Pry is unavailable) with the gem
pre-loaded and several sample messages and helper methods ready to use.

```bash
bundle exec bin/console
```

**Pre-loaded variables:**

| Variable | Type | Description |
| --- | --- | --- |
| `invite` | `SIPRequest` | INVITE with SDP body and telecom params (rn, npdi, ani, dialcode) |
| `compact` | `SIPRequest` | INVITE using compact header forms (f/t/v/m/i) |
| `redirect` | `SIPResponse` | 300 Redirect response |
| `INVITE_RAW` | `String` | Raw SIP string for the INVITE fixture |
| `COMPACT_RAW` | `String` | Raw SIP string for the compact-headers fixture |
| `REDIRECT_RAW` | `String` | Raw SIP string for the redirect fixture |

**Console helper methods:**

| Method | Description |
| --- | --- |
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

See [AGENTS.md](AGENTS.md) for project conventions and architecture.

---

## Documentation

Deeper guides live in [docs/](docs/README.md), which also carries the documentation conventions
for this repo.

| Document | Type | Description |
| --- | --- | --- |
| [docs/README.md](docs/README.md) | Index | Document index, naming rules, and Diataxis conventions |
| [docs/architecture_blueprint.md](docs/architecture_blueprint.md) | Reference | Module hierarchy, parse pipeline, layer dependencies, ADRs, extension patterns |
| [docs/extensions.md](docs/extensions.md) | How-to | PRACK, REFER, Replaces, UPDATE, SUBSCRIBE/NOTIFY, session timers, Reason, Privacy |
| [docs/agent.md](docs/agent.md) | How-to | Agent tier lifecycle, callbacks, YAML config, registration and outbound |
| [docs/transport.md](docs/transport.md) | How-to | UDP, TCP, TLS, SCTP, WebSocket setup and transport selection |
| [docs/security.md](docs/security.md) | Explanation | Core and agent security boundaries, identity verification, application responsibilities |
| [docs/infrastructure_companions.md](docs/infrastructure_companions.md) | Explanation | State ownership, persistence, timers, queues, and broker integration boundaries |
| [docs/rfc_index.md](docs/rfc_index.md) | Reference | Every RFC's implementation status, source files, and known deviations |
| [docs/benchmarking.md](docs/benchmarking.md) | How-to | Run the current benchmark, record reproducible results, and interpret historical figures |
| [docs/rfc/](docs/rfc/) | Reference | 33 RFC text files for offline cross-checking. Never edit these. |

Project-level files:

| File | Description |
| --- | --- |
| [AGENTS.md](AGENTS.md) | Source of truth for conventions, parse contract, Ruby style, and testing rules |
| [CLAUDE.md](CLAUDE.md) | Pointer at `AGENTS.md`, so the two cannot disagree |
| [CHANGELOG.md](CHANGELOG.md) | Version history and release notes |
| [spec/support/blueprints.rb](spec/support/blueprints.rb) | Realistic SIP message fixtures used throughout the test suite |
