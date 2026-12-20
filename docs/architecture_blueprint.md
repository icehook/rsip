# RSIP Project Architecture Blueprint

Architecture reference for maintainers and applications embedding RSIP. Use the
[RFC index](rfc_index.md) for standards coverage and deliberate deviations.

This reference describes committed library behavior, not pending working-tree changes.

---

## Table of Contents

1. [Architectural Overview](#1-architectural-overview)
2. [Architecture Visualization](#2-architecture-visualization)
3. [Core Architectural Components](#3-core-architectural-components)
4. [Architectural Layers and Dependencies](#4-architectural-layers-and-dependencies)
5. [Data Architecture](#5-data-architecture)
6. [Cross-Cutting Concerns](#6-cross-cutting-concerns)
7. [Service Communication Patterns](#7-service-communication-patterns)
8. [Technology-Specific Patterns](#8-technology-specific-patterns)
9. [Implementation Patterns](#9-implementation-patterns)
10. [Testing Architecture](#10-testing-architecture)
11. [Architectural Decision Records](#11-architectural-decision-records)
12. [Architecture Governance](#12-architecture-governance)
13. [Extension and Evolution Patterns](#13-extension-and-evolution-patterns)
14. [Blueprint for New Development](#14-blueprint-for-new-development)

---

## 1. Architectural Overview

RSIP is a Ruby gem that parses, builds, and processes SIP (Session Initiation Protocol) messages
and implements supporting protocol machinery (transactions, dialogs, proxy helpers, registration,
authentication, DNS resolution). It intentionally does not aim for full RFC 3261 compliance;
instead it prioritises real-world telecom correctness: carrier-grade routing fields (ANI, RN, NPDI,
dial codes), tolerant parsing of malformed or non-UTF-8 input, and compact-header support.

RSIP is a layered, in-process library, not a SIP server or an MVC application. The protocol
model and state machines are available without the optional networking tier. At the edges,
the application supplies adapters and executes side effects: message delivery, timers, and
durable state. This uses ports-and-adapters ideas without imposing a framework or a uniform
interface on every component. Explicit `require` lists and entry-point tests maintain the tier
boundary; they do not prevent an application from importing a narrower file directly.

### Guiding Principles

- **Lazy-by-default parsing.** Each header parses on first `parsed_value` access. `deep_parse`
  forces eager parsing; strict message validation can also read individual typed values.
- **Rebuild rather than mutate.** URI and user modification via `regenerate` returns a new
  object. Proxy helpers that change wire fields rebuild messages rather than editing in place.
- **Parse and build stay inverse.** A builder refuses to emit a value its own parser cannot read
back: `DiversionHelper#add_diversion` rejects a counter or limit outside `1*2DIGIT`, the
telephone-event writers reject out-of-range fields, and `ResourcePriorityHelper.valid?` checks the
grammar it will later meet. Emitting something the library cannot re-parse is a bug, not caller
error.
- **Deployment facts are parameters, not guesses.** Trust boundaries, roles, and admission
decisions arrive as arguments (`trusted_source:`, `recipient_role:`, `supported:`), because the
RFCs leave them to local policy. Nothing in the library pretends to know who is trusted.
- **Pure state machines.** Transaction FSMs perform no I/O, spawn no threads, and communicate
entirely through `Result` value objects containing an ordered `:actions` array.
- **Lenient / strict duality.** Message and lower-level start-line and URI parsers accept
  `:strict`. A strict lower-level parser can return `nil`; `Message.parse` raises when it
  cannot classify a message. Standalone header value parsers do not share a universal mode.
- **Indifferent access at key boundaries.** Message header maps, URI attributes, and
  parser options accept string and symbol keys. Event, action, and constructor contracts
  are defined separately.
- **Two-tier loading.** Core parsing has zero async dependencies. The agent tier is an explicit
opt-in with a Ruby version gate, ensuring `require "rsip"` never pulls in the `async` gem family.

### Two-Tier Architecture

| Tier | Ruby | Entry point | Scope |
| ------ | ------ | ------------- | ------- |
| **Core** | `>= 2.7` | `require "rsip"` | Parsing, building, transactions, dialogs, proxy, auth, registrar, grammar, resolver, SDP, tree, request helpers, subscriptions |
| **Agent** | `>= 3.3` | After Core, `require "rsip/agent"` | Agent lifecycle, callbacks, messaging, transport, and identity verification integration |

These are the declared floors in [the gemspec](../rsip.gemspec). The
[CI workflow](../.github/workflows/ci.yml) runs the default suite on Ruby 3.0, 3.2, 3.3, and 3.4;
version-gated Agent specs skip below 3.3. The dedicated Agent job runs `spec/agent` only on 3.3.
Ruby 2.7 is declared, not covered by this matrix.

The application declares `async`, `async-websocket`, and `io-event` when it uses the Agent entry
point. Only `Transport::WebSocket` uses Async for transport I/O; the Agent runner is thread-based.
`async-io` is not a dependency. See [load paths](#329-load-paths).

### Technology Stack

| Concern | Technology and dependency boundary |
| --- | --- |
| Packaged runtime | `activesupport` (indifferent access and blank/present), `hashie`, `i18n`, and `phonelib` are declared runtime dependencies. `TelURI` loads `phonelib` on demand. |
| Standard-library integrations | DNS via `resolv`; wire and state handling uses Ruby strings and hashes; identity helpers use `json` and `openssl`. |
| Optional runtime integration | `dnsresolver` when available; Agent uses app-installed Async gems. The gemspec also declares the Async gems for development on Ruby 3.3+. |
| Development | Bundler, RSpec 3, RuboCop, Ruby LSP, YARD (installed separately). [Gemfile](../Gemfile) adds development and platform-scoped dependencies. |
| Packaging and deployment | `gem build rsip.gemspec` packages tracked files. The application deploys the gem in its own process; the CI workflow is a test workflow, not a deployment pipeline. |

---

## 2. Architecture Visualization

### 2.1 System Context (C1)

```mermaid
flowchart LR
    Peer["Remote SIP peer"] <-->|"SIP traffic"| IO["Socket adapter"]
    subgraph Host["Embedding Ruby application"]
        IO
        App["Application: UA, proxy, or registrar"]
        Agent["Optional RSIP Agent tier"]
        Core["RSIP Core"]
        App -->|"call directly"| Core
        App -->|"opt in and wire"| Agent
        App -->|"own I/O and timers"| IO
        Agent -->|"use protocol types and helpers"| Core
    end
    Core -->|"explicit resolver calls"| DNS["DNS service"]
    App -->|"persist snapshots if needed"| Store["Application storage"]
```

### 2.2 Container Diagram (C2)  --  Core Tier

```mermaid
flowchart TD
    App["Application"]
    App -->|"parse or build"| Message["Message and builders"]
    App -->|"feed events or request protocol decisions"| Protocol["Transactions, dialogs, registrar, registration, subscriptions"]
    App -->|"resolve next-hop candidates"| DNS["Message::Resolver"]
    Message --> Parser["Parser and optional grammar validation"]
    Message --> Header["Header factory: standard and compact names"]
    Message --> Model["SIPRequest or SIPResponse"]
    Model --> Header
    Model -->|"request_uri"| URI["SIPURI, SIPUser, TelURI"]
    Header -->|"typed values where applicable"| URI
    Protocol --> Model
    Protocol -->|"return results or decisions"| App
    DNS --> Backend["Injected DNS backend"]
```

These are component groups inside one gem, not separately deployed containers. A resolver call
is explicit; parsing does not resolve hostnames.

### 2.3 Container Diagram (C2)  --  Agent Tier

```mermaid
sequenceDiagram
    participant App as Application
    participant Agent as Agent runner
    participant Sender as Sender adapter
    participant Manager as Transport manager
    participant Core as Core parser and transaction layer
    App->>Agent: send_message(to, body)
    Agent-->>App: message ID (queued)
    Agent->>Sender: deliver built SIPRequest
    Sender-->>Agent: return normally or raise
    Agent-->>App: message_sent or message_failed callback
    App->>Manager: receive_inbound(bytes or message, source options)
    Manager->>Core: parse bytes if needed and match transaction if configured
    Core-->>Manager: parsed message and optional transaction match
    Manager-->>App: message and transaction
```

The sender and manager are independent integration seams. The default sender does no I/O, so a
`:message_sent` callback alone does not prove a packet was sent or received. An installed sender
must raise to report failure; its return value is ignored. Request construction happens before
the sender's exception handler. `Agent#run` does not create a transport manager, accept inbound
traffic, or drive registration or transaction timers. See [Agent integration](agent.md) and
[transport integration](transport.md).

### 2.4 Parse-Time Data Flow

```mermaid
flowchart TD
    Raw["Raw SIP bytes"] --> Normalize["Normalize LF only if no CRLF is present"]
    Normalize --> Split["Read start line and header block"]
    Split --> Heading["Parse request or response heading"]
    Split --> Headers["Unfold lines; split multi-hop Via; instantiate headers"]
    Heading --> Message["Build SIPRequest or SIPResponse and index headers"]
    Headers --> Message
    Message --> Validate["Run enabled strict and grammar checks"]
    Validate --> Caller["Return message or raise on validation failure"]
    Caller -->|"parsed_value or force_parse!"| Typed["Convert raw value through the typed header parser"]
    Caller -->|"serialize"| Wire["Return retained wire data after normalization"]
```

### 2.5 Transaction FSM Flow (INVITE Client Example)

```mermaid
stateDiagram-v2
    [*] --> calling: schedule initial timers
    calling --> proceeding: 1xx, cancel A and notify TU
    proceeding --> proceeding: 1xx, notify TU
    calling --> calling: A fires, request retransmit
    calling --> accepted: 2xx, cancel A and B, notify TU and start M
    proceeding --> accepted: 2xx, cancel B, notify TU and start M
    calling --> completed: 3xx-6xx, request ACK and start D
    proceeding --> completed: 3xx-6xx, request ACK and start D
    calling --> terminated: B fires, report timeout
    proceeding --> terminated: B fires, report timeout
    accepted --> accepted: repeated 2xx, notify TU
    completed --> completed: repeated 3xx-6xx, request ACK
    accepted --> terminated: M fires
    completed --> terminated: D fires
```

The embedding application sends the initial INVITE, schedules Timer B and (on UDP) Timer A,
then consumes [the FSM's ordered actions](../lib/rsip/transaction/invite_client.rb).
A transport error also terminates the FSM. TU means transaction user, the application layer
that receives responses; it generates the ACK for a 2xx.

---

## 3. Core Architectural Components

### 3.1 `RSIP::Message`  --  Entry Point Module

**File:** `lib/rsip/message.rb`

**Purpose:** Public parse API. Orchestrates line normalization, heading extraction, header
collection, message instantiation, and optional strict/grammar validation.

**Key methods:**

| Method | Description |
| --- | --- |
| `.parse(data, options)` | Main entry point; returns SIPRequest or SIPResponse |
| `.lazy_parse(data, options)` | Delegates to `.parse`; signals caller expects few header accesses |
| `.deep_parse(data, options)` | Parses then calls `force_parse!` on the result |

**Pipeline stages (private methods map 1:1):**

| Method | Responsibility |
| --- | --- |
| `_normalize_line_endings` | Replace bare LF with CRLF only if no CRLF is present |
| `_extract_heading` | first line -> request or response hash |
| `_collect_headers` | remaining lines -> Header array (with unfolding + Via expansion) |
| `_unfold_header_lines` | RFC 7.3.1 folding |
| `_expand_via_hops` | comma-separated Via per-hop split |
| `_instantiate_message` | SIPRequest or SIPResponse construction |
| `_validate_strict_message!` | Content-Length and CSeq checks (opt-in) |
| `_validate_grammar!` | ABNF violation collection (opt-in) |

**Key constants:** `REQUIRED_SIP_VERSION = "2.0"`, `REQUIRED_MESSAGE_HEADERS = %w[via to from
call-id cseq]`,
`CONTINUATION_LINE_REGEXP`, `VIA_HEADER_PREFIX_REGEXP`, `VIA_HOP_SPLIT_REGEXP`.

**Usage example:**
```ruby
msg = RSIP::Message.parse(raw_invite)
msg.method          # => "INVITE"
msg.request_uri     # => #<SIPURI>
msg.headers_by_key("via").length  # => number of Via hops

# Eager:
msg = RSIP::Message.deep_parse(raw)
msg.to_h            # full plain-Hash representation
```

### 3.2 `RSIP::Message::Parser`  --  Regex Parser Module

**File:** `lib/rsip/message/parser.rb`

**Purpose:** Stateless regex-based parsing of SIP Request-Lines, Status-Lines, URIs, and user
parts. Used directly via `extend self`; `Parser` itself mixes in `Header` for header parsing
helpers. No other module includes `Parser`.

**Key regex constants:**

| Constant | Pattern | Matches |
| --- | --- | --- |
| `REQUEST_LINE_REGEXP` | `^(method)\s(uri)\sSIP/(version)` | Request first line |
| `RESPONSE_LINE_REGEXP` | `^SIP/(version) (status) (reason)` | Response first line |
| `URI_REGEXP` | `^(tel\|sips?):component...` | Full SIP/tel URI |
| `URI_FROM_AOR_REGEXP` | display name or bare addr-spec | Address-of-record |
| `USER_REGEXP` | user part with optional params | URI user component |
| `PARAMS_REGEXP` | `;key=value` segments | URI or header params |

**Key methods:**

| Method | Returns | Notes |
| --- | --- | --- |
| `parse_request_line(data, options)` | Heading hash with `:method`, `:uri`, `:version` | Strict mode validates against `STRICT_REQUEST_METHODS` |
| `parse_response_line(data, options)` | Heading hash with `:version`, `:status`, `:reason` | Strict mode validates 100-699 range |
| `parse_uri(s, options)` | `SIPURI`, `TelURI`, or `nil` | Fast path for clean ASCII |
| `parse_user(data)` | `SIPURI::SIPUser` or nil | Extracts user + params |
| `parse_address_of_record(data)` | `SIPURI` from AOR | Handles `<uri>` and bare uri |
| `value_to_sip_uri(value)` | `SIPURI` or nil | Accepts nil / SIPURI / Hash / String |

**Performance optimisation:** `parse_uri` has a fast path that skips UTF-8 normalization and
percent-decoding when the raw string is ASCII-only without `%` or `+` characters.

**Strict mode limits:** `STRICT_REQUEST_METHODS = %w[INVITE ACK BYE CANCEL REGISTER OPTIONS PRACK
NOTIFY MESSAGE SUBSCRIBE REFER UPDATE INFO PUBLISH]`, `STRICT_URI_TRANSPORTS = %w[udp tcp sctp
tls]`.

### 3.3 `RSIP::Message::Header`  --  Header Registry and Factory

**File:** `lib/rsip/message/headers/header.rb`

**Purpose:** Central registry of all SIP header types. Provides `STANDARD_FORMAT` and
`COMPACT_FORMAT` lookup tables, the `parse_line` factory, and `order_by_line_number`.

**Factory dispatch chain:**
```text
parse_line(line)
  -> extract key and value via LINE_MATCH_REGEXP
  -> lookup standard key in STANDARD_FORMAT (lowercased)
  -> if not found, lookup compact char in COMPACT_FORMAT
  -> if not found, return GenericHeader (passthrough)
  -> instantiate the typed class as klass.new(key, value, nil, line_number: line_number)
     (format is derived inside GenericHeader#initialize)
```

**All concrete header subclasses** are defined inside the module. Each overrides:

| Method | Purpose | Example |
| --- | --- | --- |
| `self.parse_value(v, options)` | Parse raw value -> ParsedValue | `CSeqHeader` returns `{seq:, method:}` |
| `default_name` | Canonical header name | `"CSeq"`, `"Via"` |
| `compact_name` | Single-char compact form (optional) | `"v"`, `"f"`, `"t"` |

The standard and compact registries in `header.rb` are the source of truth for which fields
dispatch to typed headers. Most classes inherit from `GenericHeader` directly; the three
`Security-*` headers share an intermediate `SecurityMechanismHeader` base. Representative
types:

| Header class | ParsedValue type | Compact |
| --- | --- | --- |
| `ViaHeader` | Hash: version, protocol, host, port, params | `v` |
| `ToHeader` / `FromHeader` | SIPURI | `t` / `f` |
| `ContactHeader` | Array of SIPURI | `m` |
| `CSeqHeader` | Hash: seq (Integer), method (String) | none |
| `CallIDHeader` | String (passthrough) | `i` |
| `RouteHeader` / `RecordRouteHeader` | Array of SIPURI | none |
| `MaxForwardsHeader` | Integer | none |
| `ContentTypeHeader` | Hash: type, subtype, params | `c` |
| `ContentLengthHeader` | Integer | `l` |
| `PAssertedIdentityHeader` | SIPURI | none |
| `SessionExpiresHeader` | Hash: expires (Integer), params | `x` |
| `WWWAuthenticateHeader` / `AuthorizationHeader` | Hash: scheme, params | none |
| `IdentityHeader` | Hash: passport, params | none |
| `ReasonHeader` | Array of Hash (protocol, cause, text) | none |
| `EventHeader` | Hash: event_type, params | `o` |
| `SubscriptionStateHeader` | Hash: state, reason, expires, params | none |
| AllowEventsHeader, PrivacyHeader, ReplacesHeader, ReferSubHeader, HistoryInfoHeader, DiversionHeader, SIPETagHeader, SIPIfMatchHeader, MinSEHeader, RSeqHeader, RAckHeader, and 43 simpler types |

### 3.4 `RSIP::Message::Header::GenericHeader`  --  Base Header

**File:** `lib/rsip/message/headers/generic_header.rb`

**Key attributes:** `key`, `value`, `line_number`, `parsed`, `format` ("standard" or "compact").

**Lazy parse contract:**
```ruby
header.parsed?          # => false  (until first access)
header.parsed_value     # triggers self.class.parse_value(@value)
header.parsed?          # => true   (after first access)
header.parsed_value.object  # the structured result (SIPURI, Hash, Array, Integer, String)
```

### 3.5 `RSIP::Message::Header::ParsedValue`  --  Value Wrapper

**File:** `lib/rsip/message/headers/parsed_value.rb`

Wraps the structured parse result. Key methods:

| Method | Purpose |
| --- | --- |
| `to_sip_uris` | Extracts all SIPURI objects from wrapped value (recursive walk for arrays) |
| `to_plain` | Deep conversion to plain Ruby types for serialization |

### 3.6 `RSIP::Message::SIPURI`  --  URI Value Object

**File:** `lib/rsip/message/sip_uri.rb`

**Purpose:** Represents a parsed SIP, SIPS, or tel URI (RFC 3261 Section 19.1, RFC 3966). All
components stored in `@attributes` (indifferent access). Immutable modifications via `regenerate`.

**Key attributes:** `schema`, `user`, `password`, `host`, `port`, `params`, `headers`, `full`.

**Telecom-specific methods:**

| Method | Purpose |
| --- | --- |
| `rn(regexp)` | Routing number from URI params or user params |
| `npdi` / `npdi?` | Number Portability Database Indication value / predicate |
| `gruu?` / `pub_gruu` / `temp_gruu` | GRUU detection (RFC 5627) |
| `sip_instance` | Instance ID from `+sip.instance` param (RFC 5627) |
| `reg_id` | Outbound registration ID (RFC 5626) |
| `host_as_fqdn` / `host_as_ip` | DNS resolution helpers |
| `feature_tags` / `feature_tag?(tag)` | RFC 3841 feature tags from Contact header params |

**Equality semantics (RFC 3261 Section 19.1.4):**
```ruby
SIPURI.equivalent?(a, b)
# Compares: scheme (case-insensitive), user (case-sensitive for sip:),
# host (case-insensitive), port (default 5060/5061),
# URI params transport/user/ttl/method/maddr (must match if present in both),
# all URI headers (must match exactly)
```

**Encoding and reconstruction:**

`user_string`, both `params_string` methods, and `headers_string` encode by default using
`URI::DEFAULT_PARSER.escape`. Pass positional `false` for raw output. The parsed components
remain decoded. SIP separators such as `;` and `=` are retained, `#` becomes `%23`, and UTF-8
characters are escaped byte by byte.

`regenerate` returns a new object and builds parameter/header strings once. For compatibility,
rebuilt `full` retains the raw username. `uri_encode` escapes the entire current `full` string;
it also escapes literal `%` and is not idempotent on already encoded content. Consumers building
Contact templates should use `user.user_string` and the parameter helpers directly.

**Inner class `SIPURI::SIPUser`:**
- `user` (raw username), `user_string(encode = true)`, `params` (indifferent hash), `full`
- `params_string(encode = true)` serializes parameters; pass `false` for raw output
- `prefix(regexp)`, `dialcode(regexp)`, `rn(regexp)`, `npdi`, `npdi?`
- `regenerate(options)` returns new object

**Immutable modification example:**
```ruby
uri = Parser.parse_uri("sip:alice@atlanta.com;transport=udp")
modified = uri.regenerate(host: "proxy.example.com",
                          merge_params: { lr: nil },
                          blacklisted_params: ["transport"])
# original unchanged; modified is new SIPURI with build_full! called
```

### 3.7 `RSIP::Message::SIPRequest`  --  Request Domain Object

**File:** `lib/rsip/message/sip_request.rb`

**Purpose:** Represents a parsed SIP request. Provides O(1) header lookup, telecom helpers,
response building, and serialization.

**Key data structures:**
- `@data` -- raw SIP string
- `@heading` -- `{method:, uri:, version:}`
- `@headers` -- ordered array of GenericHeader
- `@headers_map` -- `{canonical_lowercase_name => [Header, ...]}` built at init

**Telecom helpers (carrier-grade routing oriented):**

| Method | Source | Overridable? |
| --- | --- | --- |
| `ani(regexp)` | P-Charge-Info, P-Preferred-Identity, P-Asserted-Identity, From (in order) | yes (`@ani=` writer) |
| `dialcode(regexp)` | Request-URI user part | yes (`@dialcode=` writer) |
| `rn(regexp)` | Request-URI params | yes (`@rn=` writer) |
| `npdi?` / `npdi` | Request-URI user params | yes (`@npdi=` writer) |
| `prefix(regexp)` | Request-URI user prefix | yes (`@prefix=` writer) |
| `transaction_id` | Top Via branch + method (RFC 17.2.3) | computed |
| `call_id` | Call-ID header | computed |

**Serialization / building:**

| Method | Purpose |
| --- | --- |
| `self.build(method, uri, version, headers, body)` | Construct from parts |
| `build_sip_response(status, additional_headers)` | Copy mandatory headers to response |
| `to_sip_string(options)` | Serialize with Content-Length recalculation |
| `self.serialize_sip(start_line, headers, body)` | Low-level serialization |
| `to_h` | Deep plain-Ruby hash |
| `force_parse!` | Eager parse all headers |
| `fully_parsed?` | Predicate for parse state |

**Method predicates:** `invite?`, `ack?`, `bye?`, `cancel?`, `register?`, `options?`,
`prack?`, `notify?`, `message?`, `subscribe?`, `refer?`, `update?`, `info?`, `publish?`
(all generated dynamically from `STRICT_REQUEST_METHODS`).

### 3.8 `RSIP::Message::SIPResponse`  --  Response Domain Object

**File:** `lib/rsip/message/sip_response.rb`

**Purpose:** Represents a parsed SIP response. Mirrors SIPRequest structure. Key additions:

- `BASE_HEADER_KEYS = %w[to from call-id cseq via max-forwards]` -- copied from request in
  `build_sip_response`
- `self.build(version, status, headers, options)` -- constructs from parts
- `status_code` / `status` / `reason` accessors (`reason_phrase` lives on `RSIP::ResponseCode`)

### 3.9 `RSIP::Dialog`  --  Dialog State Machine

**File:** `lib/rsip/dialog.rb`

**Purpose:** RFC 3261 Section 12 dialog lifecycle.

**States:** `:early` -> `:confirmed` -> `:terminated`.

**Factory methods:**
- `self.from_uac(request, response)` -- UAC perspective (from INVITE + 1xx/2xx)
- `self.from_uas(request, local_tag:)` -- UAS perspective (from INVITE + locally chosen tag)

**Key data:** `call_id`, `local_tag`, `remote_tag`, `local_cseq`, `remote_cseq`,
`route_set` (frozen Array), `remote_target` (Contact URI), `local_uri`, `remote_uri`.

**Key methods:**

| Method | Purpose |
| --- | --- |
| `validate_in_dialog_request(request)` | Returns `true` or raises `SIPError` / `SIPParserError` |
| `route_request(request)` | Pre-loads Route / Request-URI per RFC 12.2.1.1 |
| `confirm!` / `terminate!` | State transitions |
| `early?` / `confirmed?` / `terminated?` | State predicates |

**Loose/Strict Routing:** `route_request` implements RFC 3261 Section 12.2.1.1, preferring
loose routing (Route URI with `lr` param) and falling back to strict routing by placing
the original Request-URI into a new Route header.

### 3.10 `RSIP::Transaction`  --  State Machine FSMs

**Files:** `lib/rsip/transaction/`

**Four FSMs, all pure (no I/O, no threads):**

| FSM | RFC Section | Purpose |
| --- | --- | --- |
| `InviteClient` | 17.1.1 + RFC 6026 | INVITE client transaction |
| `InviteServer` | 17.2.1 | INVITE server transaction |
| `NonInviteClient` | 17.1.2 | Non-INVITE client (BYE, CANCEL, REGISTER, etc.) |
| `NonInviteServer` | 17.2.2 | Non-INVITE server |

**Uniform contract:** Every state transition method returns a `Result` value object:

```ruby
Result = Struct.new(:state, :actions)
# actions is Array of Hashes, e.g.:
#   { type: :send_response, response: sip_response }
#   { type: :start_timer, timer: Timer.new(name: :timer_a, interval_ms: 500) }
#   { type: :cancel_timer, name: :timer_b }
#   { type: :report_transport_error }
```

**Supported event methods per FSM:**

| Method | Purpose |
| --- | --- |
| `receive_response` | Client FSM response event; the runner sends the original request |
| `receive_request` / `send_response` | (Server FSMs) Transport events |
| `timer_fired(timer_name)` | Timer expiry callback |
| `transport_error` | Lower-layer failure notification; check each FSM's signature |

**`Transaction::Timer`** value objects carry `name` and `interval_ms`. Callers schedule them.

**`Transaction::Timers`** module provides RFC 3261 Appendix A constants: `T1 = 500ms`, `T2 =
4000ms`,
`T4 = 5000ms`, `TIMER_A` through `TIMER_K`, `TIMER_M`.

**`Transaction::Layer`** -- Registry keyed by `transaction_id = "branch:method"`:

| Method | Purpose |
| --- | --- |
| `create_client(request, transport:)` | Creates InviteClient or NonInviteClient |
| `create_server(request, transport:)` | Creates InviteServer or NonInviteServer |
| `match_client(response)` | Find client FSM by top Via branch + CSeq method |
| `match_server(request)` | Find server FSM by top Via branch and request method; ACK can match INVITE |
| `remove(transaction_id)` | Manual teardown |
| `active_count` | Number of active transactions |

**INVITE Client FSM states (RFC 6026 update):**

```text
:calling   -> initial; Timer A (retransmit), Timer B
:proceeding -> provisional received; Timer A cancelled
:accepted   -> 2xx received (NEW in RFC 6026); Timer M runs
:completed  -> 300-699 received; Timer D runs
:terminated -> terminal
```

### 3.11 `RSIP::Proxy`  --  Proxy Helpers

**Files:** `lib/rsip/proxy/`

| Sub-module | RFC | Responsibility |
| --- | --- | --- |
| `ViaHelper` | 16.4, 16.6, 16.7, 16.11 | Add/remove Via, validate top Via, decrement Max-Forwards |
| `StatelessForwarder` | 16 | Forward requests statelessly; copy Record-Route; strip Route |
| `ResponseContext` | 16.7 | Identify upstream target from Via chain |
| `TargetResolver` | 16.5 | Select next-hop URI from route set |
| `CancelGenerator` | 9.1 | Build CANCEL matching an INVITE |

Proxy helpers that rewrite wire fields return rebuilt messages rather than mutating their
inputs. Lookup and validation helpers return decisions or routing data:

```ruby
# ViaHelper.add_via returns a NEW request:
forwarded = RSIP::Proxy::ViaHelper.add_via(
  request,
  sent_by: "proxy.example.com:5060",
  transport: "UDP",
  branch: "z9hG4bK" + SecureRandom.hex(16),
  rport: true
)
```

### 3.12 `RSIP::Auth`  --  Authentication

**Files:** `lib/rsip/auth/`

| Class | RFC | Responsibility |
| --- | --- | --- |
| `DigestChallenge` | 3261 s.22.2 + RFC 7616 | Build 401/407 challenges |
| `DigestResponse` | 3261 s.22.2 + RFC 7616 | Compute a client response and format an Authorization value |
| `Identity::Passport` | 8225/8588 | Canonical JSON, ES256 signing, keyed verification |
| `Identity::AuthenticationService` | 8224 | Sign a SIP request without mutating it |
| `Identity::VerificationService` | 8224 | Verify using caller-supplied certificate and trust inputs |
| `Identity::CertificateValidator` | 8226 | Local X.509 path, TNAuthList, and revocation checks |
| `ShakenStir` | 8224/8225/8588 | Backward-compatible delegation; use the identity API for new code |

**DigestChallenge usage:**
```ruby
challenge = RSIP::Auth::DigestChallenge.generate(realm: "example.com", algorithm: "SHA-256")
header = RSIP::Auth::DigestChallenge.build_header(challenge)
# Use this value in a WWW-Authenticate or Proxy-Authenticate response header.
```

**Identity API -- PASSporT signing:**
```ruby
passport = RSIP::Auth::Identity::Passport.sign(
  profile: :shaken,
  orig: "14085551234",
  dest: "14085555678",
  attest: "A",
  origid: SecureRandom.uuid,
  x5u: "https://cert.example.com/cert.pem",
  private_key_pem: ec_private_key_pem
)
# => compact JWS string
```

**Supported algorithms:** ES256 (ECDSA using P-256 and SHA-256). Default PASSporT header:
`{ "alg": "ES256", "typ": "passport", "x5u": <certificate-url> }`, plus `"ppt": "shaken"` when
`profile: :shaken`.

### 3.13 `RSIP::Registrar`  --  In-Memory Registrar

**File:** `lib/rsip/registrar.rb`

**Purpose:** RFC 3261 Section 10 binding store. Pure in-memory; no I/O.

**Key constants:** `DEFAULT_EXPIRES = 3600`, `MIN_EXPIRES = 60`.

**Key methods:**

| Method | Purpose |
| --- | --- |
| `process_register(request)` | REGISTER handler: returns 200 OK, 423, or 400 |
| `lookup(aor)` | Prunes expired entries, then returns the bindings for the AOR |
| `bindings` | Raw binding store (`attr_reader`) |
| `prune_expired(aor)` | Private; drops entries whose `:expires_at` has passed |

**Binding store structure:** `{ aor_string => [{ contact:, expires_at:, call_id:, cseq: }, ...] }`

### 3.14 `RSIP::Message::Resolver`  --  RFC 3263 DNS Resolver

**File:** `lib/rsip/message/resolver.rb` + 3 backend files

**Purpose:** Implements RFC 3263 Section 4 transport-selection via NAPTR -> SRV -> A/AAAA chain.

**Selection algorithm:**
```text
resolve(uri, options) -> Array of { transport:, host:, port:, source: }
  1. Parse URI (SIPURI or string)
  2. If host is an IP address, return a single candidate at the default/explicit port
  3. If the URI carries an explicit port, A/AAAA lookup at that port
  4. If the URI transport param or sips scheme fixes the transport, SRV then A/AAAA
  5. Otherwise NAPTR (filtered by :supported_transports), then SRV per transport
  6. SRV records sort by priority ascending, weight descending
  7. Return candidates
```

**Backends:** `Backends::DNSResolverBackend` (optional `dnsresolver` gem -- default) and
`Backends::ResolvBackend` (Ruby stdlib `resolv`), selected with the `:prefer_resolv_backend`
option. There is no environment-variable switch.

### 3.15 `RSIP::Grammar`  --  ABNF Rule Registry

**File:** `lib/rsip/grammar.rb` + `sip_grammar.rb` + 4 combinator files

**Registered rules:** 9 (`:sip_version`, `:method_strict`, `:method`, `:status_code`,
`:reason_phrase`, `:field_name`, `:message_header`, `:request_line`, `:status_line`)

**Purpose:** Named ABNF grammar rule registration and validation. The SIPGrammar module
defines RFC 3261 Section 25 ABNF rules as transliterated Ruby constants.

**Key methods:**

| Method | Purpose |
| --- | --- |
| `define_rule(name, pattern, description)` | Register a named PatternRule |
| `rule(name)` | Retrieve a PatternRule |
| `validate(name, input)` | String -> Boolean (full-string match) |

**PatternRule** always enforces full-string anchoring (`\A...\z`) regardless of whether the
caller supplies anchors in the pattern.

### 3.16 `RSIP::SDP`  --  SDP Wrapper

**File:** `lib/rsip/sdp.rb`

**Purpose:** RFC 8866 / RFC 4566 SDP body parser with RFC 3264 offer/answer negotiation.

**Key methods:**

| Method | Purpose |
| --- | --- |
| `media_types` | Array of media names from `m=` lines |
| `codecs_for_media(type)` | RTP payload type numbers |
| `connection_info` | Connection address from `c=` line |
| `direction` / `direction_for_media(i)` | Session and media direction attributes |
| `media_sections` | Parsed media sections (`m=`, `a=`, `c=` per section) |
| `fingerprints` / `fingerprint?` | RFC 8122 `a=fingerprint` entries (session and media level) |

**Offer/Answer:** `SDP::OfferAnswer.answer(offer, supported_codecs:, local_host:,
local_audio_port:)`
generates an answer SDP string.

### 3.17 `RSIP::Message::Body`  --  Body Wrapper

**File:** `lib/rsip/message/body.rb`

Wraps body with MIME type interpretation. Default Content-Type for INVITE is `application/sdp`
(RFC 3261 Section 7.4.1); default for MESSAGE is `text/plain` (RFC 3428 Section 4).

### 3.18 `RSIP::Message::Framing`  --  Framing Constants

**File:** `lib/rsip/message/framing.rb`

Constants: `CRLF = "\r\n"`, `HEADER_BODY_SEPARATOR = "\r\n\r\n"`, plus `frame_headers` /
`frame_body` /
`validate_framing`.

### 3.19 `RSIP::Tree` / `RSIP::CharTree`  --  Data Structures

**File:** `lib/rsip/tree.rb`

Generic n-ary tree with `Node` class (key, values, children, parent). `CharTree` subclass inserts
and finds character-by-character for prefix-based routing and pricing lookups.

### 3.20 `RSIP::ResponseCode`  --  Status Code Wrapper

**File:** `lib/rsip/response_code.rb`

Wraps integer status code with category predicates (`provisional?`, `success?`, `redirect?`,
`client_error?`, `server_error?`, `global_failure?`), `reason_phrase` lookup, `can_fork?`
(RFC 3261 Section 16.7), and `affects_dialog?`.

### 3.21 `RSIP::Agent`  --  Agent Tier Runtime

**Files:** `lib/rsip/agent/`

The supported entry point is `require "rsip/agent"` after `require "rsip"`. The entry point
enforces the Ruby >= 3.3 floor and loads the runtime and its optional dependencies.

**`RSIP::Agent::Configuration`** -- block DSL and YAML configuration, both validated eagerly
(`Configuration.build` for the block DSL, `Agent.from_config(path)` for YAML):

```ruby
RSIP::Agent::Configuration.build do |c|
  c.sip do |sip|
    sip.aor = "sip:alice@example.com"
    sip.outbound_proxy = "sip:proxy.example.com:5060"
    sip.credentials = { "username" => "alice", "password" => "secret" }
  end
  c.transport do |t|
    t.protocols = [:udp, :tcp]
    t.bind_port = 5060
  end
end
```

**`RSIP::Agent`** -- Thread-based lifecycle with event loop:

| Method | Purpose |
| --- | --- |
| `run` | Run the loop on the calling thread until stopped |
| `start` | Start the loop in a background thread and return that thread |
| `stop(timeout = nil)` | Signal shutdown; join a background runner unless called by that runner |
| `on(event, &block)` | Register callback (`:registered`, `:message`, `:message_sent`, etc.) |
| `send_message(to, body, content_type:)` | Queue a MESSAGE for delivery |
| `running?` | Predicate |

**Agent event methods** (defined in `lib/rsip/agent/event_loop.rb`):
- `SUPPORTED_EVENTS`: `:registered`, `:registration_failed`, `:message`, `:message_sent`,
`:message_failed`, `:unregistered`, `:transport_up`, `:transport_down`
- `emit` dispatches in the calling thread; `emit_async` queues dispatch on the runner
- Handler exceptions are captured in `handler_errors` with `:event`, `:error`, `:message`, `:time`
- Queues have no size bound; `stop` does not close application-owned transports

**`RSIP::Agent::Identity::CredentialFetcher`** and
**`RSIP::Agent::Identity::VerificationService`** load with the tier
(`lib/rsip/agent/identity.rb`). When called by the application, they retrieve and cache
STIR/SHAKEN credentials and perform verification using the core verifier. Loading the tier
does not install an identity callback or enable verification on incoming requests.

### 3.22 RSIP Transport Layer

**Files:** `lib/rsip/transport/`

UDP, TCP, WebSocket, and Manager load with `require "rsip/agent"`. TLS and SCTP require
explicit loading by the application. See [load paths](#329-load-paths).

| Class | RFC | Purpose |
| --- | --- | --- |
| `Transport::UDP` | 3261 s.18.1.1 | UDP socket with MTU guard (default 1300 bytes) |
| `Transport::TCP` | 3261 s.18.1.2 | Pooled TCP connections with Content-Length framing |
| `Transport::WebSocket` |  --  | WebSocket transport wrapping `Async::WebSocket::Client` |
| `Transport::Manager` | 3263 | Orchestrator: transport selection, Via stamping, inbound dispatch |
| `Transport::SCTP` |  --  | SCTP `SOCK_SEQPACKET` socket (stdlib; not agent-loaded) |
| `Transport::TLS` |  --  | TLS socket transport (stdlib; not agent-loaded) |

**`Transport::Manager`** responsibilities:

1. **Transport selection:** Explicit transport wins; otherwise a pre-Via payload up to and
   including `max_udp_bytes` uses UDP, and a larger payload uses TCP. DNS candidate selection
   and failover are separate.
2. **Via stamping** (RFC 3261 Section 8.1.1.1): prepends Via with `sent_by` and a generated branch.
3. **Inbound handling:** Parses raw strings in the default mode or accepts a pre-parsed message.
   With source host and port, it stamps the top Via of a request. It returns any match from an
   injected `Transaction::Layer`; it does not feed events into the matched FSM.

---

### 3.23 `RSIP::Message::TelURI`  --  tel: URI Value Object

**File:** `lib/rsip/message/tel_uri.rb`| **RFC:** 3966

Extends `SIPURI` with RFC 3966 semantics. A tel: URI carries a telephone number that is either
global (leading `+`) or local, in which case a `phone-context` parameter disambiguates it.
Loaded by `require "rsip"`.

### 3.24 Request Helper Modules  --  Method and Extension Builders

**Files:** `lib/rsip/message/*_helper.rb`, `options_handler.rb`

Stateless, pure builders. None perform I/O; each returns new message objects rather than mutating
its inputs, following the same contract as the proxy helpers in 3.11.

| Module | RFC | Responsibility |
| --- | --- | --- |
| `CancelHelper` | 3261 Section 9 | Build and match CANCEL requests |
| `ByeHelper` | 3261 Section 15 | Build BYE from dialog state, route set, local CSeq |
| `MessageHelper` | 3428 | Build MESSAGE (pager-mode instant messaging) |
| `OptionsHandler` | 3261 Section 11 | Build 200 OK for OPTIONS, including Allow |
| `PrackHelper` | 3262 | Reliable provisional responses; RSeq and RAck |
| `ReferHelper` | 3515 | Build REFER and handle Refer-To |
| `ReferSubHelper` | 4488 | Refer-Sub header; suppress the implicit subscription |
| `ReplacesHelper` | 3891 | Replaces header for attended transfer and call pickup |
| `SessionTimerHelper` | 4028 | Session-Expires, Min-SE, refresher negotiation |
| `SubscribeNotifyHelper` | 6665 | SUBSCRIBE and NOTIFY construction, Event parsing |
| `PrivacyHelper` | 3323 | Privacy header token list |
| `ReasonHelper` | 3326 | Reason header; loaded by `lib/rsip.rb` |
| `UpdateHelper` | 3311 | Build UPDATE, with or without an SDP body |
| `InfoHelper` | 2976 | Build INFO; body and Content-Type chosen independently |
| `InfoHandler` | 2976 | UAS policy: 481 with no matching call leg, 415 for an unsupported body, else 200 |
| `DiversionHelper` | 5806 | Read and append Diversion entries; counter and limit stay `1*2DIGIT` |
| `HistoryInfoHelper` | 7044 | Read History-Info entries and their index parameters |
| `EarlyMediaHelper` | 5009 | P-Early-Media directions, the gated flag, direction-to-media-line mapping |
| `ChargeInfoHelper` | 8496 | P-Charge-Info URI plus the gateway and application-server role gates |
| `SecurityAgreementHelper` | 3329 | Security-Client/Server/Verify negotiation (3.34) |
| `TrustedIdentityHelper` | 3325 | P-Asserted-Identity validation and trust gates (3.34) |
| `ResourcePriorityHelper` | 4412 | r-value namespaces, validation, mandatory 417 policy |
| `CallerPreferences` | 3840/3841 | Accept-Contact and Reject-Contact matching and scoring (3.33) |
| `ContentLanguageHelper` | 3066 | Content-Language tag validation |
| `PrivacyService` | 3323 | Applies the privacy functions instead of only reading the header (3.30) |

All of these are stateless and perform no I/O; the two decision helpers (`InfoHandler`,
`PrivacyService`) return their verdict as Hash keys rather than raising, so the caller owns the
response code.

Worked examples for every extension module above: [extensions.md](extensions.md).

### 3.25 `RSIP::Subscription` / `RSIP::ReferSubscription`  --  Event Subscription State

**Files:** `lib/rsip/subscription.rb`, `lib/rsip/refer_subscription.rb`
**RFCs:** 6665 / 3265, and 3515 Section 2.4.2

`Subscription` tracks one event subscription through `:pending` -> `:active` -> `:terminated`.
The notifier creates it on SUBSCRIBE; the subscriber refreshes with a positive Expires or
terminates with `Expires: 0`. It follows ADR-0003: every event method (`subscribe_request`,
`notify_request`, `expire`) returns a `Result {state:, actions:}` value object.

`ReferSubscription` models the implicit subscription a REFER creates to the `refer` event package,
whose NOTIFY bodies report transfer progress. `ReferSubHelper` (3.24) suppresses it.

**Note: `ReferSubscription` does NOT follow the ADR-0003 Result contract.** Unlike `Subscription`
and the transaction FSMs, `accepted!` and `done!` return `self`, not `Result`. State transitions
are simple mutations (`@state = :terminated`). Both classes are pure (no I/O), but only
`Subscription` exposes the declarative `actions` array that callers interpret.



### 3.26 `RSIP::RegistrationSet`  --  Client Outbound Registration

**File:** `lib/rsip/registration_set.rb`| **RFC:** 5626 Section 3

Manages up to `max_flows` reg-ids per AOR. Each flow is keyed by its own reg-id while one
`+sip.instance` value identifies the UA across the set, so one dead connection does not cost
reachability. Core-tier state only; establishing the connections is the caller's job.

`RSIP::Registration::Client` is the single-flow sibling: it carries `+sip.instance` and `reg-id`
on Contact, holds the Service-Route vector from a 2xx REGISTER (RFC 3608 Section 6.1), discards it
when a re-registration is refused (Section 6.1), and tracks contact expiry against the refresh
timer. Both classes export `to_h` / `from_h` for persistence (ADR-0011).

The response reader, digest handshake, and snapshot validator are separate from the transitions:

| Module | Responsibility |
| --- | --- |
| `RSIP::Registration::ResponseReader` | Reads challenge, Service-Route, and expiry fields through `headers_by_key` |
| `RSIP::Registration::DigestHandshake` | Parses the selected challenge and builds the credential value |
| `RSIP::Registration::Snapshot` | Checks snapshot version, state, and requirements for migrating version 1 |

The caller builds REGISTER from the returned action, sends it, and schedules refreshes.
See [registration migration](infrastructure_companions.md#registration-snapshot-migration).

### 3.27 `RSIP::Resolver::*`  --  Transport Selection and Failover

**Files:** `lib/rsip/resolver/`

Distinct from `RSIP::Message::Resolver` (3.14), which performs the NAPTR/SRV/A lookups. This family
holds the selection policy layered on top of them.

| Module | RFC | Responsibility |
| --- | --- | --- |
| `TransportSelector` | 3263 Section 4.1 | URI transport param or sips scheme wins; numeric IP skips DNS |
| `SRVResolver` | 3263 Section 4.2, 2782 | SRV priority and weight ordering |
| `FailoverCache` | 3263 Section 5 | Mark a failed server unavailable for a TTL, exclude from selection |

### 3.28 `RSIP::Transaction::Layer`  --  Transaction Registry

**File:** `lib/rsip/transaction/layer.rb`| **RFC:** 3261 Section 17

Stores active transaction FSMs keyed by a transaction ID derived from the Via branch parameter plus
the CSeq method. `Transport::Manager` (3.22) matches inbound messages against it. The layer holds
the registry; the FSMs in 3.10 hold the state.

### 3.29 Load Paths

`RSIP::RTP`, `RSIP::Message::UpdateHelper`, `RSIP::Outbound`, and `RSIP::Registration` are loaded
by the Core entry point.

TLS and SCTP are optional explicit imports:

| File | Constant | Prerequisite |
| --- | --- | --- |
| `lib/rsip/transport/sctp.rb` | `RSIP::Transport::SCTP` | The file alone (stdlib `socket` required lazily) |
| `lib/rsip/transport/tls.rb` | `RSIP::Transport::TLS` | Core plus `rsip/transport/tcp` |

These socket transports do not require async merely to load. The supported agent entry point
still gates its combined lifecycle/networking API at Ruby 3.3. Applications can require the
socket classes individually, as shown in [the transport guide](transport.md#what-gets-loaded).

**Entry-point coverage.** `require "rsip/agent"` was broken for a period without the suite
noticing: the gemspec declared both `async >= 2.0` and `async-io >= 1.0`, and those no longer
co-resolve (`async-io` 1.43 requires the `async/wrapper` file `async` 2.x removed), so the
`begin`/`rescue LoadError` block re-raised on every load. It went unseen because every spec in
`spec/agent/` except `entry_point_spec.rb` requires the four `lib/rsip/agent/*.rb` files directly
and never touches `lib/rsip/agent.rb`. The `async-io` dependency is now dropped, and
`spec/agent/entry_point_spec.rb` loads the entry point in a subprocess so a regression fails the
suite instead of only the users. Direct-require specs are convenient but they do not cover the
file users actually require; keep at least one example that does.

**Agent tier needs the core loaded first.** `require "rsip/agent"` does not pull in `lib/rsip.rb`:
`Transport::Manager` calls `RSIP::Proxy::ViaHelper`
(`lib/rsip/transport/manager.rb:130`), and `Agent#send_message` reaches `Header.parse_line` through
`rsip/message/message_helper`. Both are core-tier. The supported sequence is `require "rsip"` then
`require "rsip/agent"`, which is what `spec/agent/entry_point_spec.rb` does.

### 3.30 `RSIP::Message::PrivacyService` -- Applying the RFC 3323 Functions

**File:** `lib/rsip/message/privacy_service.rb` | **RFC:** 3323 Sections 4.2, 5, 5.1

`PrivacyHelper` (3.24) reads and writes the header. `PrivacyService` performs the network
intermediary's obligations over a header array:

```ruby
result = RSIP::Message::PrivacyService.apply(
  request, contact_uri: "sip:proxy.example.com"
)
result["message"]     # rebuilt message with the sanitized headers
result["applied"]     # => ["header"] when the header privacy function ran
result["deferred"]    # supported levels left in Privacy for the caller to perform
result["unsupported"] # => ["id"] when a critical level cannot be honoured
result["failed"]      # => true when the caller must answer 500
request.serialize     # unchanged: the input is never modified
```

`apply` rebuilds the message instead of mutating the input, because `SIPRequest#serialize`
replays the retained wire data. On `failed`, `"message"` is the input message, unchanged, so the
caller can answer 500. Supported levels this service did not perform remain in the `Privacy`
header and are reported as `deferred`; the caller is responsible for performing them.

| Clause | Behaviour |
| --- | --- |
| 5 | `none` alone short-circuits; `none` combined with another priv-value is malformed and cannot bypass the critical check |
| 5 | `critical` plus an unsupported level returns `failed` with the offender listed, headers untouched for the 500 |
| 5.1 | header privacy replaces the first Via with the service's Via (kept when none is supplied), drops later Vias and Record-Route, replaces Contact with a URI that must dereference to it |
| 5 | each performed level leaves the Privacy header; when only `critical` remains the header is removed and the `privacy` Proxy-Require tag stripped |

`request: false` skips Via rewriting for responses. Restoring the stripped values on later
in-dialog messages needs per-dialog state and stays with the caller (3.9).

### 3.31 `RSIP::Publication` -- RFC 3903 Event State Publication

**File:** `lib/rsip/publication.rb` | **RFC:** 3903 Sections 4.2-4.5, 5

The fifth pure state machine, alongside the four transaction FSMs (3.10), with its own result
shape: `Result = Struct.new(:state, :actions, :etag)`, because the entity-tag travels with every
transition.

```text
:initial --publish--> :publishing --2xx + SIP-ETag--> :published
:published --refresh / modify / remove--> :publishing
:publishing --2xx to a removal--> :removed
:publishing --412--> :initial        (entity-tag discarded)
:publishing --other failure--> :published when a tag is held, else :initial
```

| Method | RFC clause enforced by the API shape |
| --- | --- |
| `publish(body)` | 4.2: no SIP-If-Match, body required |
| `refresh` | 4.3: SIP-If-Match set, no body argument exists |
| `modify(body)` | 4.4: SIP-If-Match and body both required |
| `remove` | 4.5: SIP-If-Match plus `Expires: 0`, no body argument |
| `receive_response(status:, etag:)` | 4.3: a 2xx stores the new tag, and a 2xx without SIP-ETag keeps the stored one |

A refusal returns to a retryable state, so the object is never stuck in `:publishing`. `to_h` /
`from_h` carry the version key and a `"removing"` flag, so a removal awaiting its response still
ends `:removed` after a round trip (ADR-0011).

### 3.32 `RSIP::RTP::TelephoneEvent` -- RFC 4733 Named Events

**File:** `lib/rsip/rtp/telephone_event.rb` | **RFC:** 4733 Sections 2.3.1-2.3.5

Four-byte DTMF and tone payload codec: `event` (0-255), the E bit, `volume` (0-63 dBm0),
`duration` (timestamp units). `parse(data)` decodes, `serialize` re-encodes, `end?` reports the E
bit. RTP framing itself is `RSIP::RTP::Packet` (RFC 3550); RTCP lives beside it.

The writers enforce each field range because the packed second byte shares the E bit with the
volume, so an out-of-range value would spill into its neighbour. Encoding rejects a zero
duration, which Section 2.3.5 reserves for state reports; decoding accepts it, because receivers
meet such reports on the wire.

### 3.33 `RSIP::Message::CallerPreferences` -- RFC 3841 Matching

**File:** `lib/rsip/message/caller_preferences.rb` | **RFCs:** 3841 Section 7.2, 3840 feature tags

| Method | Behaviour |
| --- | --- |
| `matches?(contact, accept_value)` | Every predicate term matches |
| `score(contact, accept_value)` | Fraction of terms satisfied, for q-value ordering |
| `reject_match?(contact, reject_value)` | The whole predicate fails when any named tag is absent from the contact |
| `candidate?(contact, accept_value, rejects:)` | Accepted and not rejected |

Numbers compare mathematically with the RFC's operators, `<...>` strings compare case
sensitively, bare strings case-insensitively. Feature extraction from a registration store and
the implicit-preference sweep of Section 7.2.2 stay with the location service; the module takes
the contact's feature hash as given.

### 3.34 Security Mechanism Agreement and Asserted Identity

**Files:** `lib/rsip/message/security_agreement_helper.rb`,
`lib/rsip/message/trusted_identity_helper.rb`
**RFCs:** 3329 Sections 2.2, 2.3.1; 3325 Sections 5, 6, 7, 8, 9.1

Both modules take the deployment fact the RFC leaves to local policy, the trust boundary, as a
parameter instead of guessing it.

`SecurityAgreementHelper` (3329): `select` picks the client's preferred mechanism from the
server's list by q-value; `verified?` checks Security-Verify against Security-Server;
`add_client_headers` emits Security-Client plus `sec-agree` in Require and Proxy-Require;
`add_security_server` builds the 494 response; `strip_sec_agree` removes the tag once verified.

`TrustedIdentityHelper` (3325): `valid_identity?` enforces the one- or two-value form (sip or
sips, plus optional tel, in either order); `asserted_identity(message, trusted_source:)` returns
nil for an untrusted source (Section 8); `sanitize_untrusted` removes asserted values that
arrived from an untrusted element and then appends the authenticated identity, or leaves them
removed when authentication produced none (Section 5); `keep_asserted?` applies the Section 7
`id` / `none` privacy gate; `strip_preferred` implements the Section 6 forwarding-proxy MUST.

The related `ResourcePriorityHelper.rejection_required?` returns true only when Require or
Proxy-Require carries `resource-priority` and no namespace is shared, which is the Section 4.6.2
mandatory 417; admission control itself stays with the caller.

---

## 4. Architectural Layers and Dependencies

### 4.1 Layer Map

```text
Layer 0 -  Root namespace
  RSIP (response codes, FQDN helpers, RESPONSE_CODES constant)

Layer 1 -  Parsing infrastructure
  RSIP::Message::Parser            (stateless regex; includes Header; builds SIPURI/TelURI)
  RSIP::Message::Header            (registry + factory; value parsers call Parser)
  RSIP::Message::Header::GenericHeader   (base class; uses ParsedValue)
  RSIP::Message::Header::ParsedValue     (wrapper; conversion calls Parser and SIPURI)
  RSIP::Message::SIPURI / SIPUser        (value objects; SIPURI calls Parser and RSIP DNS helpers)
  RSIP::Message::TelURI                  (extends SIPURI with RFC 3966 semantics)

Layer 2 -  Domain objects
  RSIP::Message                    (orchestrator; depends on Parser, Header, SIPRequest,
                                    SIPResponse)
  RSIP::Message::SIPRequest        (depends on Parser, Header, SIPURI)
  RSIP::Message::SIPResponse       (depends on Header, SIPURI)
  RSIP::Message::Body              (standalone MIME interpretation; no Framing dependency)
  RSIP::Message::Framing           (pure constants module)

Layer 3 -  Protocol modules
  RSIP::Dialog                     (depends on SIPRequest, SIPResponse)
  RSIP::Transaction::*             (depends on SIPRequest, SIPResponse, Timer value objects)
  RSIP::Proxy::*                   (depends on SIPRequest, SIPResponse, Header factory)
  RSIP::Auth::*                    (depends on SIPRequest, SIPResponse, openssl)
  RSIP::Registrar                  (depends on SIPRequest, SIPResponse)
  RSIP::Grammar                    (no runtime deps on SIP objects; uses Regexp)
  RSIP::SDP                        (standalone SDP parser/offer-answer; RFC 8122
                                    #fingerprints / #fingerprint?)
  RSIP::Message::*Helper           (23 pure builders and decision helpers: CANCEL, BYE, MESSAGE,
                                    PRACK, REFER, Refer-Sub, Replaces, session timers,
                                    SUBSCRIBE/NOTIFY, privacy, Reason, UPDATE, INFO, Diversion,
                                    History-Info, P-Early-Media, P-Charge-Info,
                                    Security-Client/Server/Verify, P-Asserted-Identity,
                                    Resource-Priority, Caller-Preferences, Content-Language;
                                    plus OptionsHandler)
  RSIP::Subscription               (RFC 6665 subscription FSM)
  RSIP::ReferSubscription          (RFC 3515 implicit refer subscription)
  RSIP::RegistrationSet            (RFC 5626 client outbound flows)
  RSIP::Transaction::Layer         (transaction registry keyed by branch + method)
  RSIP::Outbound                   (RFC 5626 flow and keep-alive value objects;
                                    KeepAlive#tick emits the double-CRLF ping)
  RSIP::Registration::Client       (REGISTER lifecycle; pure, no transport; Contact
                                    carries +sip.instance and reg-id, not ob)
  RSIP::Registration::ResponseReader / DigestHandshake
                                   (response header reads and challenge answers;
                                    duck-typed, no message class requirement)
  RSIP::RTP                        (RFC 3550/3551 packet and RTCP structures; RFC 4733
                                    TelephoneEvent payload codec)
  RSIP::Publication                (RFC 3903 event state FSM: :initial -> :publishing ->
                                    :published -> :removed; pure, Result{state, actions, etag})
  RSIP::Message::PrivacyService    (RFC 3323 privacy functions applied to a header array; pure)

Layer 4 -  Infrastructure
  RSIP::Message::Resolver          (depends on Parser, SIPURI, DNS backends)
  RSIP::Resolver::*                (failover cache, SRV resolver, transport selector)
  RSIP::ResponseCode               (standalone lookup + predicate wrapper)
  RSIP::Tree / CharTree            (standalone data structures)

Layer 5 -  Agent tier (require "rsip/agent", Ruby >= 3.3)
  RSIP::Agent                      (lifecycle, event loop, messaging)
  RSIP::Transport::UDP/TCP/WebSocket (socket wrappers loaded by rsip/agent)
  RSIP::Transport::TLS/SCTP         (explicit-load only; not loaded by rsip/agent)
  RSIP::Transport::Manager          (orchestrator; depends on ViaHelper, Transaction::Layer)
```

### 4.2 Dependency Rules

- Core modules may collaborate with other core modules. Helpers use message and URI types;
  transaction and dialog objects use parser and header behavior.
- Core does not import the agent tier. The dependency direction is from agent to core.
- Core auth uses stdlib `openssl` and `json`; DNS uses the resolver infrastructure.
- Async dependencies are loaded by the explicit agent entry point, not by `require "rsip"`.

### 4.3 Circular Dependencies

The core entry point establishes the load order for message types, headers, parsers, helpers,
and auth modules. An `extend self` declaration exposes namespace methods; it does not itself
load another file or resolve a circular dependency.

Use `require "rsip"` before the examples in this reference. Narrow direct requires can have
prerequisites, such as loading TCP before its TLS subclass. Entry-point specs test the public
loading paths separately from class-level behavior.

There is no `require` cycle. `Parser` includes `Header`, and `Header.parse_value` calls
`Parser.parse_address_of_record` at runtime; the load order in `lib/rsip.rb` satisfies both.

### 4.4 Abstraction Mechanisms

| Mechanism | Where Used |
| --- | --- |
| `GenericHeader` base class + typed subclasses | `Header.parse_line` uses the standard and compact registries; unknown fields use `GenericHeader` |
| `Result` Struct (value object) | 4 transaction FSMs; `Publication` carries its own 3-field result (`state`, `actions`, `etag`) |
| `Timer` value object | Transaction module |
| `ParsedValue` wrapper | Lazy parse return type |
| `Resolver::Backend` abstract interface | `Backends::ResolvBackend` / `Backends::DNSResolverBackend` |
| `SIPRequest.build` / `SIPResponse.build` | Factory methods |
| `Configuration::Section` DSL | Agent configuration |

### 4.5 Dependency Injection Seams

| Caller supplies | Consumer | Contract |
| --- | --- | --- |
| DNS backend | `Message::Resolver.resolve(uri, :backend => backend)` | Record lookups; the resolver returns candidates, not connections |
| Clock | `Resolver::FailoverCache.new(:clock => clock)` | Callable returning current time for TTL decisions |
| Transport map and optional transaction layer | `Transport::Manager.new(transports, options)` | Send through a configured adapter; return inbound message and an optional match |
| Configuration and sender integration | `Agent` | Validated settings and a callable accepting a built request; the sender hook is private |
| Connector, TLS context, or WebSocket client factory | Individual transport | Substitute the I/O dependency without changing message handling |
| Timer scheduler and action dispatcher | Embedding application | Schedule timer descriptors and feed expiry events back to state machines |

---

## 5. Data Architecture

### 5.1 Domain Model Structure

```text
SIPRequest / SIPResponse
  @data        String                    raw message
  @heading     HashWithIndifferentAccess first-line fields
  @headers     Array<GenericHeader>      insertion order
  @headers_map Hash{Symbol => Array}     canonical-name -> headers (O(1) lookup)

GenericHeader
  @key          String                   raw header name
  @value        String | nil             raw header value (unparsed)
  @line_number  Integer | nil            position in original message
  @parsed_value ParsedValue | nil        nil until first access
  @format       "standard" | "compact"

ParsedValue
  @object       Object                   SIPURI | Hash | Array | Integer | String | nil

SIPURI
  @attributes HashWithIndifferentAccess
    :schema    String                    "sip", "sips", "tel"
    :user      SIPUser | nil
    :password  String
    :host      String
    :port      String | Integer | nil    raw from parser; #port returns Integer
    :params    Hash | nil                #params upgrades to indifferent access
    :headers   Hash | nil                #headers returns {} when absent
    :full      String

SIPURI::SIPUser
  @attributes HashWithIndifferentAccess
    :user      String
    :params    HashWithIndifferentAccess   e.g. { rn: "15555550000", npdi: nil }
    :full      String
```

**State export (ADR-0011).** `SIPURI`, `SIPUser`, and `TelURI` expose `to_h`. The `TelURI`
export is descriptive, not constructor-shaped: it has `"phone_number"` rather than `"user"`.
`Dialog`, `RegistrationSet`, and `Registration::Client` add `self.from_h`
(`Registration::Client` exports version 2 without password or authorization and accepts the
password as a keyword on restore);
`Outbound::KeepAlive` rebuilds via keyword arguments. Not all snapshots are fully restorable:
the subscription types require manual field selection, `Outbound::Flow` loses failed state,
and transaction FSMs have no `from_h` and export only part of their reconstruction inputs.
`SIPRequest#to_h` and `SIPResponse#to_h` use `"version"` for the SIP version and do not carry the
schema version key; `SIPURI`, `SIPUser`, and `TelURI` also omit it.

### 5.2 Header Lookup Pattern

Headers are stored in two parallel structures:
- `@headers` -- ordered Array used to rebuild a SIP string. `serialize` returns retained wire
  data, not a new rendering from that array.
- `@headers_map` -- indifferent Hash keyed by canonical lowercase name, built once at init.

Compact names are resolved to canonical names during map construction:
```ruby
key = header.format == 'compact' ? header.default_name.downcase.to_sym : header.key.downcase.to_sym
```

Lookups must use the canonical name: a compact `v` header is stored under `:via`, so
`headers_by_key("via")` returns it, while `headers_by_key("v")` looks up `:v` and returns an
empty array.

### 5.3 Lazy vs. Eager Parsing

```ruby
# Lazy (default)  --  header values are un-parsed strings:
msg = RSIP::Message.parse(raw)
msg.headers.first.parsed?        # => false
msg.headers.first.parsed_value   # triggers parse NOW; returns ParsedValue wrapping a Hash
msg.headers.first.parsed?        # => true

# Eager  --  all values parsed immediately:
msg = RSIP::Message.deep_parse(raw)
msg.headers.first.parsed?        # => true
msg.fully_parsed?                # => true

# Check:
msg.force_parse!                 # idempotent; safe to call multiple times
```

### 5.4 URI Regeneration (receiver unchanged)

```ruby
original = Parser.parse_uri("sip:alice@atlanta.com;transport=udp")
modified = original.regenerate(
  host: "proxy.example.com",
  merge_params: { lr: nil },
  blacklisted_params: ["transport"]
)
# original.full          # => "sip:alice@atlanta.com;transport=udp"
# modified.full          # => "sip:alice@proxy.example.com;lr"
# original.object_id != modified.object_id
```

`SIPURI` is not frozen: `attributes` is writable, and `build_full!`, `parse_full!`, and
`gruu_contact` mutate in place. `regenerate` is the non-mutating path.

### 5.5 Response Code Lookup

`RSIP::RESPONSE_CODES` is a mutable Hash constant mapping the RFC 3261 Section 21 codes plus the
RFC 4474 identity codes 428 and 436-438 (100-605) to their reason phrases.
`RSIP::ResponseCode` wraps an integer and provides category predicates, `can_fork?`
(provisional + redirect + server_error), and `affects_dialog?` (provisional + success).

### 5.6 Ownership, Persistence, and Caching

`Registrar` keeps bindings in memory by address of record (AOR); `RegistrationSet` groups
client flows by `reg-id` under one AOR. `Transaction::Layer` indexes active transactions.
None of these is a database repository. There is no Redis client, persistence mapper, or
cross-process state synchronization in the gem. See
[application-owned persistence](infrastructure_companions.md) and check the class-specific
round-trip constraints in [ADR-0011](#adr-0011-redis-ready-serialization-contract).

| Mechanism | Scope | Lifetime or invalidation |
| --- | --- | --- |
| Parsed header values and canonical header index | One message or header instance | Parse once per header; rebuild the message to change its headers |
| `Resolver::FailoverCache` | One cache instance | Excludes failed endpoints until TTL expires; `mark_success` removes the entry |
| TCP connections | One transport instance | Pooled per destination; closed by the transport lifecycle |
| Identity certificate cache | One Agent credential fetcher | TTL-based; not a shared store |

---

## 6. Cross-Cutting Concerns

### 6.1 Error Handling

Three exception classes in `lib/rsip/exceptions.rb`:

| Class | Parent | When raised |
| --- | --- | --- |
| `RSIP::SIPError` | `StandardError` | Bad message type, invalid dialog state, forwarding blocked |
| `RSIP::SIPParserError` | `SIPError` | Malformed message that cannot be recovered from |
| `RSIP::RFCABNFError` | `SIPParserError` | Grammar violation in strict+validate_grammar mode |

**Convention:** Parser entry points (`parse_request_line`, `parse_response_line`, `parse_uri`)
return `nil` on failure, strict mode included. `Message.parse` raises `SIPError` when the input
cannot be classified as a request or response. `SIPParserError` is raised by framing validation
and URI reconstruction. Grammar violations are computed only when `validate_grammar: true` and
are discarded in lenient mode.

**Agent tier error handling:** Event handler exceptions are captured to `handler_errors` (Array
of `{event:, error:, message:, time:}`, where `error` is the exception class name String). One
handler's failure does not interrupt remaining handlers. Transport errors (message too large,
connection refused) produce `:message_failed` events rather than raising.

### 6.2 Input Validation and Encoding

| Concern | Mechanism |
| --- | --- |
| **Encoding tolerance** | `parse_uri` preserves valid decoded UTF-8 and scrubs invalid decoded bytes. Clean ASCII without `%` or `+` skips normalization. |
| **Line endings** | `_normalize_line_endings` rewrites the input with `gsub("\n", "\r\n")` only when the input contains no CRLF at all; mixed input is parsed unchanged. |
| **Strict Content-Length** | `_validate_content_length!` checks declared vs actual body bytesize. |
| **Strict CSeq** | `_validate_cseq_for_request!` checks CSeq method matches request method. |
| **Strict method** | `parse_request_line` rejects methods not in `STRICT_REQUEST_METHODS`. |
| **Strict transport** | `parse_uri` rejects transports not in `STRICT_URI_TRANSPORTS`. |
| **Strict status code** | `parse_response_line` rejects codes outside 100-699. |
| **Grammar validation** | `_validate_grammar!` checks SIP version, required headers, status code range. |

### 6.3 Lenient / Strict API Pattern

```ruby
# Lenient (default): tolerates unknown tokens but still needs a recognizable start line.
RSIP::Message.parse(raw)

# Strict:
RSIP::Message.parse(raw, strict: true)
#   validates method, transport, CSeq, Content-Length

# Grammar validation (additive, not exclusive):
RSIP::Message.parse(raw, validate_grammar: true)
#   computes violations, discards them unless strict
RSIP::Message.parse(raw, strict: true, validate_grammar: true)
#   raises RFCABNFError on first violation
```

These options apply to the documented message and request/response/URI parser entry points.
Header helpers and standalone value parsers do not all expose the same option set.

### 6.4 Indifferent Access

Parser option hashes commonly normalize keys with `with_indifferent_access`:
```ruby
options = (options.nil? || options.empty?) ? Parser::EMPTY_OPTIONS : options.with_indifferent_access
```

The sentinel `Parser::EMPTY_OPTIONS` (`{}.with_indifferent_access.freeze`) avoids allocating a
new hash on every call that passes no options (the common case in hot parsing paths).

All header maps, heading hashes, and URI attributes also use indifferent access:
- `SIPRequest#@headers_map` -- constructed with `{}.with_indifferent_access`
- `SIPURI#@attributes` -- constructed with `attributes.with_indifferent_access`
- All heading hashes from `parse_request_line` / `parse_response_line`

### 6.5 CRLF Semantics

- All parsing splits on `"\r\n"` (the normalized separator).
- `Framing::CRLF = "\r\n"` and `Framing::HEADER_BODY_SEPARATOR = "\r\n\r\n"` are the canonical
  constants.
- Serialization (`to_sip_string`, `SIPRequest.serialize_sip`) joins lines with `"\r\n"`, appends
  `"\r\n\r\n"`, then the body. `SIPResponse.build` appends the separator but accepts no body
  argument.
- Line ending normalization (`bare LF -> CRLF`) runs once at `parse` entry.

### 6.6 Agent Configuration

Validated eagerly with a single error listing all issues:
```ruby
config = RSIP::Agent::Configuration.build do |c|
  c.sip do |sip|
    sip.aor = "sip:alice@example.com"
    sip.outbound_proxy = "sip:proxy.example.com:5060"
    sip.credentials = { "username" => "alice", "password" => "secret" }
  end
end
# Raises RSIP::SIPError with all validation failures aggregated on failure
```

`Agent.from_config(path)` safe-loads a YAML mapping without aliases and applies an optional
Ruby override block before validation. The application selects the environment's file and
supplies credentials and policy. Loading either tier does not start a service.

### 6.7 Observability and Retry Ownership

Use Agent callbacks, `handler_errors`, `last_message_error`, and returned protocol results at
the embedding boundary. The configuration includes logging preferences, but the runtime does not
install an application logger, metrics exporter, or SIP trace pipeline. Keep wire payloads and
authorization values out of routine telemetry.

Protocol retry decisions are distinct from running retries: transactions return retransmit or
timer actions; the registration client bounds challenge retries and returns another REGISTER
action when appropriate. DNS failover helpers identify another candidate. The application
does the sends and scheduling; `Transport::Manager` does not run that retry loop.

---

## 7. Service Communication Patterns

RSIP is a protocol library, not a distributed system. However, it implements several
communication patterns that are architectural in nature:

### 7.1 Synchronous Request/Response (Parse API)

```text
Caller -> RSIP::Message.parse(raw) -> SIPRequest/SIPResponse
```

This is the primary communication pattern: a caller passes a raw SIP string (from any source --
socket, file, log pipeline) and receives structured domain objects. No I/O occurs inside parsing.

### 7.2 Thread-Based Messaging (Agent Tier)

```text
Caller -> Agent.send_message(to, body, content_type:) -> message_id (String)
         Agent queues command in @command_queue
         Agent thread run loop processes command
         Agent emits :message_sent or :message_failed event
```

The agent tier uses a conventional Ruby `Thread` run loop with a `Mutex`-protected command queue
and `ConditionVariable` for wakeup. It is **not** an Async reactor: no `Async::Task`, reactor, or
Async socket is created by the Agent lifecycle. The runner thread waits on the condition variable
with a 50 ms timeout, then drains commands and events. `send_message` and `emit_async` broadcast to
wake it immediately; the timeout is only a fallback.

### 7.3 Event Publication (Agent Tier)

```text
Agent.emit(event_name, *args)
         -> dispatches to all registered handlers for event_name
         -> captures exceptions per handler (doesn't halt dispatch)
```

Supported events: `:registered`, `:registration_failed`, `:message`, `:message_sent`,
`:message_failed`, `:unregistered`, `:transport_up`, `:transport_down`. (8 events total)

### 7.4 State Machine Result Passing (Transaction FSM)

```text
State machine receives event
         -> computes transition
         -> returns Result { state:, actions: [ ] }
         -> caller reads actions array and performs I/O
```

This is a **pure-state-machine** pattern: the state machine never calls I/O functions directly.
It returns a declarative `actions` array that the caller interprets:

```ruby
result = invite_server.construction_result
result.actions.each do |action|
  case action[:type]
  when :send_provisional then transport.send(provisional_response(action[:code]))
  when :send_response    then transport.send(action[:response])
  when :resend_last_provisional, :resend_last_final then transport.resend(action)
  when :start_timer      then scheduler.schedule(action[:timer])
  when :cancel_timer     then scheduler.cancel(action[:name])
  when :report_transport_error then transport.on_error
  end
end
```

### 7.5 Transport Selection (RFC 3263)

```text
Manager.send_request(request)
         -> explicit :transport option wins
         -> else measures the pre-Via request payload
         -> if <= max_udp_bytes (default 1300): select UDP transport
         -> else: select TCP transport
         -> prepend Via stamp, then dispatch
```

This size-based choice is not the full DNS candidate resolver. On receive, the application
hands a payload or message to `Manager#receive_inbound`; the manager adds Via source metadata
when available and returns the parsed message and any transaction match. It does not advance
the matched FSM or execute its actions.

---

## 8. Technology-Specific Patterns

### 8.1 Ruby / Gem Architecture Patterns

**Module-as-namespace with `extend self`:**
```ruby
module RSIP
  module Message
    module Parser
      extend self   # Namespace methods such as Parser.parse_uri(...)
    end
  end
end
```

**Conditional dependency loading:**
```ruby
# lib/rsip/agent.rb  --  explicit version gate:
if RUBY_VERSION < "3.3"
  raise LoadError, "RSIP agent tier requires Ruby >= 3.3"
end
begin
  require "async"
  # ...
rescue LoadError => e
  raise LoadError, "Agent tier dependencies missing: #{e.message}"
end
```

**`with_indifferent_access` from ActiveSupport's Hash core extension:**
Required explicitly at `lib/rsip.rb:8`; the gem ships no monkeypatch of its own. Used for URI
attributes, header maps, and parser option hashes. Keyword constructors retain their own
named-argument contracts.

**Struct for lightweight value objects:**
```ruby
Result = Struct.new(:state, :actions)
# Used in all four transaction FSMs
# Note: Result#to_h produces Symbol keys, not String keys -- use a helper wrapper
# when persisting to Redis (see ADR-0011).
```

**Entry-point requires.** `lib/rsip.rb` explicitly loads the Core modules. The
`ReasonHelper` autoload declaration in `Message` does not defer loading through the public
Core entry point, which also requires the helper explicitly.

**ID generation with `SecureRandom`:**
- Branch parameters: `"z9hG4bK" + SecureRandom.hex(8)` (16 hex chars)
- Agent MESSAGE IDs: `"msg-#{sequence}-#{SecureRandom.hex(4)}"`

**`HashWithIndifferentAccess` as the primary data structure** for all maps (URI attributes,
header maps, heading hashes, option hashes). This does not make arbitrary keyword constructors
accept string-keyed snapshots; check each class's reconstruction API.

### 8.2 RSpec Test Patterns

**`spec_helper.rb` config:**
- Both `should` and `expect` syntax enabled
- Random order (`config.order = "random"` in `spec/spec_helper.rb`)
- `filter_run :focus` for single-spec debugging
- `require 'rsip'` at top level, with specific require for agent-tier specs

**Realistic fixtures over mocks** -- primary test data comes from `spec/support/blueprints.rb`
with real SIP message strings. `INVITE` carries P-Asserted-Identity, multi-Contact, an SDP body,
and telecom params (npdi, rn, otg) over a standard Via; `INVITE_WITH_COMPACT_HEADERS` carries the
compact set (`v`, `f`, `t`, `m`, `i`, `l`) and multi-Via.

**Transparency for all transaction tests:** no I/O; assertions check `Result.actions` contents.

---

## 9. Implementation Patterns

### 9.1 Interface Design

The gem uses Ruby's duck typing and module inclusion over formal interfaces. Key patterns:

| Pattern | Where | Example |
| --- | --- | --- |
| Base class + inheritance | Header types | `GenericHeader` -> `ViaHeader`, `FromHeader`, and other typed headers |
| Struct value objects | Transaction | `Result = Struct.new(:state, :actions)` |
| Module + `extend self` | Services | `Parser`, `Header`, `Message` |
| Abstract backend interface | DNS resolver | `Resolver::Backend` -> `Backends::ResolvBackend`, `Backends::DNSResolverBackend` |

### 9.2 Service Implementation

**Stateless registry pattern (Header):**
```ruby
module Header
  extend self

  # Excerpt: one entry per supported canonical header name.
  STANDARD_FORMAT = { "via" => ViaHeader, "from" => FromHeader }

  def parse_line(line, options = {})
    # factory dispatch based on key lookup
  end
end
```

**Stateless parser pattern (Parser):**
```ruby
module Parser
  extend self
  def parse_uri(s = '', options = {})
    # pure function: string input -> SIPURI | nil
  end
end
```

### 9.3 Immutable Proxy Helpers

All proxy methods return new objects instead of mutating inputs:
```ruby
def self.add_via(request, sent_by:, transport: "UDP")
  # ...build new headers array...
  SIPRequest.build(request.method, request.heading[:uri], "2.0", new_headers, request.body)
end
```

### 9.4 Factory Methods for Domain Objects

```ruby
# SIPRequest from parts:
SIPRequest.build("MESSAGE", "sip:bob@example.com", "2.0", headers, body)

# SIPResponse from status + copied headers:
request.build_sip_response(200, additional_headers)

# Dialog from transaction context:
RSIP::Dialog.from_uac(invite, ok_response)
RSIP::Dialog.from_uas(invite, local_tag: "a6c85cf")
```

### 9.5 Thread-Safe Command Queue (Agent Tier)

```ruby
# Producer thread:
@state_mutex.synchronize do
  @command_queue << command
  @state_cv.broadcast
end

# Consumer thread (in run loop):
commands = @state_mutex.synchronize do
  queued = @command_queue.dup
  @command_queue.clear
  queued
end
```

### 9.6 SHAKEN/STIR JWT Construction

Use the public API instead of assembling a JWS by hand:

```ruby
require "rsip"
require "openssl"

key = OpenSSL::PKey::EC.generate("prime256v1")
passport = RSIP::Auth::Identity::Passport
token = passport.sign(
  orig: "12125551212", dest: "12125551213",
  private_key_pem: key.to_pem, x5u: "https://certs.example.com/cert.pem",
  profile: :shaken, attest: "A",
  origid: "550e8400-e29b-41d4-a716-446655440000"
)
result = passport.verify(token: token, public_key: key)
result.valid  # => true
```

The signer canonicalizes JSON and converts OpenSSL's DER ECDSA signature to the JOSE
64-byte R/S representation. Directly base64url-encoding `private_key.sign` output is not
equivalent. Verification with a local key is not a certificate trust-chain decision.


---

## 10. Testing Architecture

### 10.1 Test Suite Organization

Generated from the tree; regenerate rather than hand-editing when specs are added. As of
2026-12-21 the suite is 110 spec files and 2951 examples.

```text
spec/
  agent/
    outbound/
      flow_spec.rb
      integration_spec.rb
      keep_alive_spec.rb
      outbound_spec.rb
    registration/
      client_spec.rb
      integration_spec.rb
    agent_spec.rb
    configuration_spec.rb
    e2e_spec.rb
    from_config_spec.rb
    entry_point_spec.rb
    security_spec.rb
  lib/
    rsip/
      auth/
        digest_challenge_spec.rb
        digest_response_spec.rb
        shaken_stir_spec.rb
        identity/
          authentication_service_spec.rb
          canonicalizer_spec.rb
          certificate_validator_spec.rb
          header_value_spec.rb
          passport_spec.rb
          verification_service_spec.rb
      agent/
        identity/
          credential_fetcher_spec.rb
      grammar/
        choice_spec.rb
        rule_spec.rb
        sequence_spec.rb
        token_spec.rb
      message/
        headers/
          missing_headers_spec.rb
          new_rfc_headers_spec.rb
          parsed_value_spec.rb
        body_spec.rb
        builder_spec.rb
        bye_helper_spec.rb
        caller_preferences_spec.rb
        cancel_helper_spec.rb
        charge_info_helper_spec.rb
        content_language_helper_spec.rb
        diversion_helper_spec.rb
        early_media_helper_spec.rb
        framing_spec.rb
        headers_spec.rb
        history_info_helper_spec.rb
        info_helper_spec.rb
        line_ending_normalization_spec.rb
        message_helper_spec.rb
        message_spec.rb
        new_headers_spec.rb
        options_handler_spec.rb
        parser_expanded_spec.rb
        parser_spec.rb
        parsing_modes_spec.rb
        performance_optimizations_spec.rb
        prack_helper_spec.rb
        privacy_replaces_refersub_spec.rb
        privacy_service_spec.rb
        reason_helper_spec.rb
        refer_helper_spec.rb
        resolver_backends_spec.rb
        resolver_spec.rb
        resource_priority_helper_spec.rb
        rfc4475_torture_spec.rb
        security_agreement_helper_spec.rb
        session_timer_helper_spec.rb
        sip_request_spec.rb
        sip_uri_comparison_spec.rb
        sip_uri_gruu_spec.rb
        sip_uri_spec.rb
        subscribe_notify_helper_spec.rb
        tel_uri_spec.rb
        torture_test_spec.rb
        trusted_identity_helper_spec.rb
        update_helper_spec.rb
      outbound/
        flow_spec.rb
        keep_alive_spec.rb
      proxy/
        cancel_generator_spec.rb
        response_context_spec.rb
        stateless_forwarder_spec.rb
        target_resolver_spec.rb
        via_helper_spec.rb
      resolver/
        failover_cache_spec.rb
        srv_resolver_spec.rb
        transport_selector_spec.rb
      rtp/
        telephone_event_spec.rb
      transaction/
        invite_client_spec.rb
        invite_server_spec.rb
        layer_spec.rb
        non_invite_client_spec.rb
        non_invite_server_spec.rb
        timer_spec.rb
      transport/
        integration_spec.rb
        manager_spec.rb
        sctp_spec.rb
        tcp_spec.rb
        tls_spec.rb
        udp_spec.rb
        websocket_spec.rb
      concurrency_audit_spec.rb
      dialog_spec.rb
      edge_cases_spec.rb
      grammar_spec.rb
      publication_spec.rb
      refer_subscription_spec.rb
      registrar_spec.rb
      registration_set_spec.rb
      response_code_spec.rb
      rtp_spec.rb
      sdp_spec.rb
      sip_request_spec.rb
      sip_response_spec.rb
      subscription_spec.rb
    rsip_spec.rb
  support/
    sipit/
      fixture_manifest.yml
      test1.txt .. test42.txt   (42 RFC 4475 torture fixtures)
    blueprints.rb
    mock_proxy.rb
    mock_sip_server.rb
  spec_helper.rb
```

### 10.2 Testing Conventions

- **Both `should` and `expect` syntax** configured. Match the surrounding file's style.
- **Realistic fixtures** from `blueprints.rb` cover compact headers, multi-Via, P-headers, telecom
  params (npdi, rn), and SDP bodies.
- **SIPIT torture tests** selected via `fixture_manifest.yml`, not hardcoded index numbers.
- **SIPIT manifest completeness** enforced: every fixture must be classified in
  `fixture_manifest.yml`
(`legal` / `strict` / `spot_checks`), asserted by `torture_test_spec.rb`; a new fixture without a
classification fails the suite.
- **Strict-mode outcome pinned per fixture**: every `strict`-bucket fixture has an explicit
`Message.parse(..., :strict => true)` assertion of its documented outcome. Most raise the
documented error class (`SIPError` / `RFCABNFError`); test12 (duplicate To/Call-ID) and
test19 (unterminated quote) are documented validation gaps and assert `should_not raise_error`
instead, pinning the acceptance - so any acceptance/rejection drift fails at commit time.
- **RFC 4475 coverage pinned to the index**: `docs/rfc_index.md`'s 4475 row carries each
`rfc4475_torture_spec.rb` case -> RFC section mapping; a spec asserts the index and spec
anchors agree (case name, mapped section, no duplicates), so an added torture case without a
mapping (or a mis-map) fails the suite.
- **Transaction FSM tests** assert on `Result.actions` array contents; no I/O.
- **Dialog tests** use `from_uac` / `from_uas` factory methods.
- **Randomized order** always active (`config.order = 'random'`). Tests must be order-independent.
- **One example group per normative clause** in extension specs: the group name names the RFC
  section and the MUST or SHOULD it pins, so a failing example identifies the clause that broke.
- **Builders are tested on inline literals**, not fixture files: the extension helpers take
  argument lists and return strings or header arrays, so there is no wire fixture to load.
- **Guard specs pin the parse-build inverse**: `TelephoneEvent` range writers, `DiversionHelper`
  counter and limit validation, and `ResourcePriorityHelper` namespace agreement each have an
  example that would fail if the builder started emitting a value its parser rejects.

### 10.3 Test Boundaries

| Layer | Test type | Scope |
| --- | --- | --- |
| Parser / Header | Unit | Single regex, single header class, single URI component |
| SIPRequest / SIPResponse | Unit | Full parse of fixture; header access; serialization round-trip |
| Transaction FSMs | Unit | State transitions via public methods; action array assertions |
| Dialog | Unit | Factory construction; validate_in_dialog_request; routing; transitions |
| Proxy helpers | Unit | Via manipulation; Max-Forwards; immutability of inputs |
| Resolver | Unit (DNS mocked) | Transport selection; NAPTR/SRV/A priority |
| Registrar | Unit (in-memory) | Registration lifecycle; 423 threshold; wildcard |
| SIPit and RFC 4475 corpora | Integration | Parser tolerance, strict-mode outcomes, and fixture or coverage mapping |
| Auth modules | Unit | Challenge generation; PASSPorT sign/verify |
| Agent tier | Integration | Event delivery, command queue, registration exchanges via `MockProxy`, or UDP/TCP with the loopback `MockSIPServer` |
| Public require paths | Subprocess | `spec/agent/entry_point_spec.rb` verifies real library loading without constants or dependencies leaked in from other specs |

Use DNS backend doubles, injected clocks, and sender callables to test behavior at those
boundaries. The transport integration tests use localhost sockets, not a deployed SIP peer.

### 10.4 Transparent Test Strategy

The pure-FSM design enables **transparent tests**: because FSMs produce no side effects,
tests can assert directly on the `Result` struct without mocking:

```ruby
result = invite_client.receive_response(ok_response)
expect(result.state).to eq(:accepted)
expect(result.actions).to include(
  hash_including(type: :start_timer, timer: have_attributes(name: :timer_m))
)
```

---

## 11. Architectural Decision Records

The maintained decision records are inline below. They describe architectural intent; the
component reference and specs document what has shipped and where the implementation differs.

### ADR-0001: Lazy Parsing by Default

**Context:** SIP messages can be large (multi-KB with SDP bodies), and many callers only need
the method, request URI, or a single header. Eagerly parsing all headers wastes work.

**Decision:** Parsing is lazy per-header. Raw header strings are stored; `parsed_value` triggers
computation on first access. Three entry points (`parse`, `lazy_parse`, `deep_parse`) let callers
signal intent.

**Consequence:** `to_h` is not O(0) -- it calls `force_parse!` internally, so a caller that
wants a quick "what is this message" pays the full parse cost.

### ADR-0002: Two-Tier Loading with Version Gate

**Context:** The core parsing library should work on older Ruby versions (>= 2.7). The agent tier
needs `async` gems that require Ruby >= 3.1 (practically 3.3 by dependency version constraints).

**Decision:** `require "rsip"` loads only core. `require "rsip/agent"` checks `RUBY_VERSION >=
"3.3"`
and raises a clear LoadError otherwise. Async development dependencies are conditional in the
gemspec; consumers declare the optional
agent dependencies in their own bundle.

**Consequence:** `.github/workflows/ci.yml` runs both the core and agent suites across Ruby 3.0,
3.2, 3.3, and 3.4. The gemspec floors core at Ruby >= 2.7 and gates the async development
dependencies at Ruby >= 3.3. Error text in the current agent version gate still mentions an older
core minimum; the gemspec's minimum is Ruby 2.7.

### ADR-0003: Pure State Machines (No I/O)

**Context:** Transaction FSMs are the most complex protocol logic in SIP. Embedding I/O code
(I/O calls, timers, thread spawning) inside the FSMs makes them untestable and coupled to
specific transport implementations.

**Decision:** Transaction FSMs update their own domain state and return a `Result` with an
`actions` array. They perform no I/O. Callers schedule timers, send messages, and handle errors
based on those actions.

**Consequence:** FSMs are trivially testable (transparent tests, no mocks). The caller's
scheduling layer is separated and can be tested independently. Error handling is explicit
(transport errors are actions, not exceptions inside the FSM).

### ADR-0004: Immutable URI Modification via `regenerate`

**Context:** URI objects are shared across dialog state, route sets, and headers. In-place
mutation creates aliasing bugs where one caller's modification affects another.

**Decision:** `SIPURI.regenerate(options)` returns a new object. `build_full!` is called
automatically. The receiver is never mutated. Proxy helpers follow the same pattern.

**Consequence:** Copy-based updates reduce aliasing bugs. Direct mutation of attribute hashes and
bang builders is still possible. There is an allocation cost per modification. Callers who
accumulate many modifications (e.g., rewriting a URI through multiple proxies) produce
intermediate garbage.

### ADR-0005: Indifferent Access on All API Boundaries

**Context:** Ruby programmers use string keys and symbol keys interchangeably. Hash access with
the wrong key type produces silent nil results and hard-to-find bugs.

**Decision:** Every public parse method normalises its options hash through
`with_indifferent_access`. All internal maps (header maps, URI attributes, heading hashes) use
indifferent access.

**Consequence:** Consistent string/symbol interchangeability. Slight memory overhead from
`HashWithIndifferentAccess` wrapping. The sentinel `EMPTY_OPTIONS` avoids per-call allocation
for the common no-options case.

### ADR-0006: Regex-Based Parsing over Generated Parser

**Context:** ABNF grammars can drive parser generators (PEG, Ragel, treetop). RSIP started
with regex patterns and grew organically.

**Decision:** Stay with regex-based parsing. Key patterns are frozen constants, well-tested,
and hand-optimised for common cases (ASCII fast path in `parse_uri`).

**Consequence:** Easier to read and modify than a generated parser. No build step. Slower on
very large inputs (not a concern for SIP message sizes). The `Grammar` module provides ABNF
validation that can be layered on for strict-mode checks.

### ADR-0007: RFC 6026 for INVITE Client Transaction

**Context:** RFC 3261 Section 17.1.1 transitions directly from `:calling/:proceeding` to
`:terminated` on 2xx. This causes lost ACKs in forked INVITE scenarios because the TU
receives only one 2xx and terminates the transaction.

**Decision:** Implement RFC 6026's `:accepted` intermediate state and Timer M. From
`:accepted`, retransmitted 2xx responses are still passed to the TU.

**Consequence:** Correct handling of forked INVITEs (multiple 2xx responses). Slightly more
state in the client FSM. Timer M default is 64 * T1 (~32s).

### ADR-0008: SHAKEN/STIR with ES256 Only

**Context:** RFC 8225 supports multiple JOSE algorithms. SHAKEN (RFC 8588) mandates ES256
(ECDSA P-256). Supporting additional algorithms increases maintenance burden and attack surface.

**Decision:** Implement ES256 only. Validate algorithm at construction time. Uses Ruby stdlib
`openssl` for EC key operations. No external JWT library.

**Consequence:** Simple, dependency-free implementation. No support for EdDSA, ES384, or ES512.
Adding an algorithm requires changes to key validation, signing, signature encoding, verification,
and regression tests; changing one allowlist is not sufficient.

### ADR-0009: In-Memory Registrar Only

**Context:** A full registrar with persistent storage (database, Redis) is a product integration,
not a library concern.

**Decision:** `Registrar` is pure in-memory state. Persistent backends are the caller's
responsibility.

**Consequence:** Simple, testable core. Production deployments must wrap `Registrar` with
their own persistence layer. The public API (`process_register`, `lookup`) remains unchanged.

### ADR-0010: RFC 3261 Section 19.1.4 Equality Semantics for SIPURI

**Context:** URI comparison in SIP has specific rules: some params affect identity (transport,
user, ttl, method, maddr), others do not. Ruby's default `==` based on object identity is wrong.

**Decision:** `SIPURI#==` delegates to `SIPURI.equivalent?(a, b)` which implements RFC 3261
Section 19.1.4 logic: case-insensitive scheme/host, case-sensitive user info (except tel:),
default ports (5060/5061), comparison-relevant params must match if present in both, all
headers must match.

**Consequence:** URI comparison is correct per SIP standard. `equivalent?` is also available
as a class method for callers who need to compare non-SIPURI objects.

### ADR-0011: Redis-Ready Serialization Contract

**Context:** Production deployments persist or distribute SIP state (dialogs, registrations,
subscriptions, transactions) through Redis or similar KV stores. Raw SIP message serialization
(`SIPRequest#serialize`) discards parsed state and is unsuitable for state export. Every
stateful object needs a uniform serialization contract.

**Decision:** Every stateful object implements `to_h` with String keys, a `"version"` integer
key, and JSON-native values. Round-trip via `from_h` or keyword constructor. The `Result`
struct in transaction FSMs (which uses Symbol keys) is excluded: it uses a helper wrapper for
persistence. See `AGENTS.md` ("Redis-ready serialization") for the full contract and its
"Existing coverage" table. Current gaps: `SIPURI`,
`SIPUser`, and `TelURI` omit the version key, `SIPRequest`/`SIPResponse` use `"version"` for the
SIP version only, and the FSMs have `to_h` but no `from_h`.

**Consequence:** `Dialog`, `RegistrationSet`, `Registration::Client`, and `Outbound::KeepAlive`
round-trip correctly. `Subscription` and `ReferSubscription` require manual field selection (no
`from_h`). All four transaction FSMs have `to_h` but no `from_h` -- state can be exported but
not reconstructed from the exported hash alone. `Outbound::Flow` partially loses `failed` state
on round-trip.

**Table: Serialization snapshot (AGENTS.md "Existing coverage" is the authoritative table)**

| Object | version | String keys | JSON-native | Round-trip |
| --- | --- | --- | --- | --- |
| `SIPURI` | no (nested value obj) | yes | yes | `SIPURI.new(attributes)` yes |
| `Dialog` | yes | yes | yes | `from_h` yes |
| `RegistrationSet` | yes | yes | yes | `from_h` yes |
| `Registration::Client` | yes | yes | yes | `from_h` yes |
| `Outbound::KeepAlive` | yes | yes | yes | constructor yes |
| `Subscription` | yes | yes | yes | manual only |
| `ReferSubscription` | yes | yes | yes | manual only |
| `InviteClient/Server` | yes | yes | yes | no `from_h` |
| `NonInviteClient/Server` | yes | yes | yes | no `from_h` |
| `Outbound::Flow` | yes | yes | yes | partial (failed state lost) |
| `Result` (Struct) | no | no (Symbol keys) | no (Timer objects) | n/a |

---

## 12. Architecture Governance

### 12.1 How Architectural Consistency Is Maintained

| Mechanism | Where |
| --- | --- |
| Two-tier loading via version gate | `lib/rsip/agent.rb: RUBY_VERSION < "3.3"` |
| No agent-tier imports from core | No `require "rsip/agent"` appears in any `lib/rsip/` core file |
| Immutable modification convention | `regenerate` methods, proxy helper return values |
| Pure FSM contract | `Result` Struct, no I/O in `lib/rsip/transaction/*` |
| Indifferent access | URI attributes, header maps, and parser option hashes use string/symbol-compatible keys |
| Lenient/strict duality | Message and request/response/URI parser entry points support the implemented strict checks |
| CRLF normalization | `_normalize_line_endings` at parse entry |
| Sentinel `EMPTY_OPTIONS` | Single frozen hash shared across hot paths |
| Named parser patterns | RFC-derived patterns live in constants; some hot-path patterns are frozen |
| Serialization convention | Structured `to_h` exports; reconstruction and version fields must be checked per class |
| RFC-enforcement guard (SIPit) | `fixture_manifest.yml` completeness + per-fixture strict-mode outcome assertions in `torture_test_spec.rb` (test12/test19 are documented validation gaps asserting acceptance) |
| RFC 4475 coverage pin | `docs/rfc_index.md` 4475 row case -> section mapping, cross-checked against `rfc4475_torture_spec.rb` anchors by spec |
| Faker-free test data | Realistic SIP fixtures in `blueprints.rb`, no random test data generators |
| Parse-build inverse | Builders validate the shapes they emit (`DiversionHelper`, `RTP::TelephoneEvent`, `ResourcePriorityHelper`), so a serialized value always re-parses |
| Deployment facts as parameters | `trusted_source:`, `recipient_role:`, `supported:`, `via:` - the library never assumes who is trusted or what a UA is allowed to send |
| RFC status single source | `docs/rfc_index.md`; every implemented row names the sections covered and each deliberate deviation |

### 12.2 Automated Checks

| Tool | Coverage | Trigger |
| --- | --- | --- |
| RSpec | [.github/workflows/ci.yml](../.github/workflows/ci.yml) runs the default suite on Ruby 3.0, 3.2, 3.3, and 3.4. Agent specs skip below 3.3; a separate Agent job runs `spec/agent` on 3.3. The 2.7 gemspec floor is not exercised by this matrix. | Pushes and pull requests to `master` |
| RSpec (RFC-enforcement guards) | SIPit manifest completeness, per-fixture strict-mode outcomes (test12/test19 acceptance-gap assertions), RFC 4475 index/spec anchor pinning | `bundle exec rspec spec/lib/rsip/message/torture_test_spec.rb` |
| YARD doc coverage | Public API documentation | Local: `yard stats --list-undoc` (`yard` is not bundled) |
| RuboCop (configured) | Style/lint | Local: `bundle exec rubocop` |
| Documentation | Run changed Ruby examples; check internal links, fences, heading levels, and RFC references per [documentation conventions](README.md#documentation-conventions). | Local; no dedicated Markdown or YARD CI job |

### 12.3 Documentation Conventions

- **YARD docstrings** on every public method, class, and module. RFC references in every method
docstring (`# RFC 3261 Section 17.2.3: transaction ID = branch + method.`).
- **User-facing docs** separate from API docs: `README.md` (quick start + API overview),
`docs/` (deep guides). Diataxis document type system (tutorial / how-to / reference / explanation).
- **File naming:** lowercase snake_case for all `.md` files under `docs/`.
- **Architecture blueprint** regenerated after significant changes.
- **Ruby floor claims:** `rsip.gemspec` (`required_ruby_version`, metadata `rsip.core_ruby`) and
`docs/README.md` say the core tier supports Ruby >= 2.7. `AGENTS.md`'s architecture table says
>= 3.0, which conflicts with the gemspec. The gemspec is authoritative until `AGENTS.md` is
corrected; that file is outside this documentation pass.

### 12.4 Review Processes Evident in the Codebase

- `AGENTS.md` documents review practices: "Every edit is surgical: it touches what the task
requires and nothing adjacent" and "Every behavior change in the diff is covered by a spec."
- `.rubocop_todo.yml` is an auto-generated baseline of pre-existing offenses; do not add rules to
  it, and do not treat a clean run as the bar (`AGENTS.md` "Ruby style").
- `spec/support/` provides an in-process `MockProxy` for registration and a loopback
  `MockSIPServer` for socket-level integration.

---

## 13. Extension and Evolution Patterns

### 13.1 Adding a New Header Type

1. Define a subclass of `GenericHeader` in `header.rb`.
2. Override `self.parse_value(v, options)` if the header needs a typed value.
3. Override `default_name` (and `compact_name` if applicable).
4. Edit the class maps in `lib/rsip/message/headers/header.rb`: add the full name to
   `STANDARD_FORMAT`, and add an entry in `COMPACT_FORMAT` only if the standard defines a
   compact spelling. Do not invent one.
5. Test wire parsing, canonical lookup, and serialization; where relevant, include repeated
   fields and both spellings. See the [header pattern](#142-implementation-templates).

### 13.2 Adding a New Transaction FSM

1. Create file following the `InviteServer` pattern (Result Struct, constructor, event methods).
2. Add `require_relative` to `lib/rsip/transaction.rb`.
3. Update `Transaction::Layer#create_client` / `create_server`.
4. Return `Result.new(@state, actions)` on event paths, including ignored events (empty actions).
   Keep scheduling and I/O out of the FSM. `Result` is positional, not a keyword struct.
5. Specify the snapshot shape separately. If adding a reconstruction API, verify that a serialized
   and restored instance emits the same next actions for the same event.

### 13.3 Adding a New Proxy Helper

1. Create file using `extend self`. Treat all inputs as immutable.
2. Add `require_relative` to `lib/rsip/proxy.rb`.
3. Add specs in `spec/lib/rsip/proxy/`.

### 13.4 Adding a New Grammar Rule

```ruby
RSIP::Grammar.define_rule(:my_token, /[a-zA-Z0-9\-]+/, "my-token = 1*(alphanum / \"-\")")
RSIP::Grammar.validate(:my_token, "hello-world")  # => true
```

### 13.5 Integrating a New DNS Backend

1. Subclass `RSIP::Message::Resolver::Backend` (`lib/rsip/message/resolver/backend.rb`).
2. Implement `lookup_naptr`, `lookup_srv`, `lookup_a`, `lookup_aaaa` (each returns an Array of
   hashes for NAPTR/SRV, an Array of address strings for A/AAAA).
3. Pass it to `RSIP::Message::Resolver.resolve(uri, :backend => my_backend)`.

### 13.6 Adding a New Parse Option

1. Add the key to option handling in `RSIP::Message.parse`.
2. Gate the new behavior behind `options[:new_option]`.
3. Preserve the lenient default (no behaviour change when the key is absent).

### 13.7 Adding a New Event Type (Agent Tier)

1. Add the symbol to `SUPPORTED_EVENTS` in `lib/rsip/agent/event_loop.rb`.
2. Call `emit(:new_event, *args)` from the relevant agent method.
3. Document the payload signature.

### 13.8 Deprecation Pattern

No formal deprecation mechanism exists yet. To deprecate a public method, add a YARD `@deprecated`
tag and a `Kernel.warn` call. Future versions may introduce `RSIP.deprecator`
(ActiveSupport::Deprecation).

### 13.9 Adding a New RFC Extension Helper

The 0.10.0 extension wave settled on one shape. Follow it:

1. Put the module at `lib/rsip/message/<name>_helper.rb`, or at `lib/rsip/<name>.rb` when it
   carries state (as `Publication` does). Use `extend self`, cite the RFC section on every public
   method, and keep the file ASCII-only.
2. Read accepted, write refused. A builder that can emit a value its own parser rejects is a bug:
   validate in the builder (`DiversionHelper#add_diversion`, the `TelephoneEvent` writers).
3. Go through `headers_by_key` and flatten both comma-separated values and repeated header lines;
   never poke at `@headers` internals.
4. Write the spec first and keep the failing run. One example group per normative clause, named
   for the section. When a valid example goes green on the first run, break the implementation on
   purpose once to prove the example can fail, then restore it.
5. Record the RFC in `docs/rfc_index.md` (status, source file, sections covered, deviations) and
   add a line under `## [Unreleased]` in `CHANGELOG.md`.
6. Wire the file into `lib/rsip.rb`. Add a deferred require only if measured load-time costs
   justify changing that pattern.
7. When the RFC leaves a decision to local policy, expose it as a required keyword argument
   instead of picking a default; document the allowed values on the parameter.

### 13.10 Compatibility Review

Check observable contracts before modifying an existing component: default parse mode and
shapes, exact wire output, canonical header lookup, action order and payload keys, and
versioned snapshots. For public renames, follow the repository's compatibility policy in
[AGENTS.md](../AGENTS.md). A compatible Ruby API change can still break an application that
reads action hashes or restores old snapshots. Exercise those boundaries in the consumer specs.

---

## 14. Blueprint for New Development

### 14.1 Development Workflow

**For a new RFC extension:**

1. Determine the correct layer: parser change, new header type, new FSM, or new protocol module.
2. Write failing specs first (RSpec, edge cases: compact headers, invalid input, strict mode).
3. Implement in the appropriate file.
4. Verify existing suite: `bundle exec rspec`.
5. Verify YARD: `yard doc` (zero warnings; `yard` is not bundled).
6. If adding a user-facing feature, update `README.md` or create a `docs/` guide.

**For a new telecom helper (ANI extraction, routing lookup):**

1. Add method to `SIPRequest` or a `Message::*Helper` module.
2. Add write accessor to support override injection.
3. Cover in `spec/lib/rsip/message/sip_request_spec.rb` or a new helper spec file.

**For a new parse option:**

1. Add key to option handling in `RSIP::Message.parse`.
2. Gate behind `options[:new_key]`.
3. Default behaviour unchanged (no regression risk).

**For agent tier additions:**

1. Put orchestration in `lib/rsip/agent/` and socket adapters in `lib/rsip/transport/`.
2. Register the optional require in `lib/rsip/agent.rb` or document an explicit adapter import.
   Keep Core free of the dependency and respect the tier's Ruby floor.
3. Put runtime integration specs in `spec/agent/`; cover public entry-point behavior if the
   require graph changed.

### 14.2 Implementation Templates

**Header type and canonical lookup.** Model the subclass on `Header::CallIDHeader`:
`default_name` supplies the full name, `compact_name` supplies the registered wire alias, and
the base `parse_value` is enough for an opaque string. Override `self.parse_value(value,
options)` only to supply a typed `ParsedValue`. This example exercises the real registrations:

```ruby
require "rsip"

raw = "OPTIONS sip:bob@example.com SIP/2.0\r\ni: example-call\r\n\r\n"
message = RSIP::Message.parse(raw)
header = message.headers_by_key("call-id").first
raise "wrong header type" unless header.is_a?(RSIP::Message::Header::CallIDHeader)
raise "wrong value" unless header.parsed_value.object == "example-call"
raise "wire data changed" unless message.serialize == raw
```

**State machine and dispatcher boundary.** The same pattern applies to other transaction FSMs:
construct with a request, schedule the exposed initial timers, and hand returned actions to the
application in order. Test the result without a sender or scheduler:

```ruby
require "rsip"

request = RSIP::Message::SIPRequest.build("INVITE", "sip:bob@example.com")
transaction = RSIP::Transaction::InviteClient.new(request, transport: :udp)
raise "wrong initial timers" unless transaction.initial_timers.map(&:name) == [:timer_a, :timer_b]

response = RSIP::Message::SIPResponse.build("2.0", 200)
result = transaction.receive_response(response)
raise "wrong state" unless result.state == :accepted
raise "wrong actions" unless result.actions.map { |action| action[:type] } ==
  [:cancel_timer, :cancel_timer, :pass_to_tu, :start_timer]
raise "wrong timer" unless result.actions.last.fetch(:timer).name == :timer_m
```

**Immutable message helper.** Use `headers_by_key` for reads, transform a new header array for
writes, and pass the original method, URI, version, and preserved body into `SIPRequest.build`.
Use [`Proxy::ViaHelper`](../lib/rsip/proxy/via_helper.rb) as the reference implementation. Wire
a new helper through its subsystem's require list and cover the rebuilt message on the wire.

### 14.3 Common Pitfalls

| Pitfall | Correct pattern |
| --- | --- |
| Mutating `@headers` in place | Build a new SIPRequest via `.build` |
| `header.parsed_value.object` without nil check | Use `parsed_value&.object` |
| Hardcoding CRLF as `"\n"` | Use `Framing::CRLF` or `"\r\n"` |
| Mixing quote styles in new files | Match the file's existing style |
| Assuming `headers_by_key` returns nil | It always returns an Array (may be empty) |
| Registering a compact name in `STANDARD_FORMAT` | Single-char compact names go in `COMPACT_FORMAT` only |
| Adding a dev tool to gemspec runtime deps | `add_development_dependency` or `Gemfile :development` |
| Calling `force_parse!` then modifying `@headers` | `@headers_map` is not rebuilt; add headers before construction |
| Rewriting `request.headers` and expecting `serialize` to change | `serialize` returns the raw `@data`; rebuild with `SIPRequest.build` (3.30's `PrivacyService` already does this for you) |
| SIPIT fixture selection by hardcoded index | Use `sipit/fixture_manifest.yml` |
| Adding a new FSM that calls I/O | Return `Result` with actions; let the caller perform I/O |
| Writing tests dependent on order | Always order-independent (RSpec random order) |

---

## Keeping This Blueprint Current

This document should be updated whenever:

- A new header type is registered in `STANDARD_FORMAT` or `COMPACT_FORMAT`.
- A new protocol module is added under `RSIP::` (e.g., a new RFC extension).
- A new parse option is added to `RSIP::Message.parse`.
- The transaction state machine contract changes (Result structure, action types, timer names).
- The error class hierarchy in `lib/rsip/exceptions.rb` changes.
- The SIPit torture corpus or `fixture_manifest.yml` classification changes
(add/remove/modify a fixture) - regenerate the testing and governance sections.
- The RFC 4475 coverage mapping in `docs/rfc_index.md` changes - keep the blueprint's
testing section consistent.
- A new runtime dependency is added to `rsip.gemspec`.
- A file under `lib/` is wired into `lib/rsip.rb` or `lib/rsip/agent.rb`, or stops being wired.
- The agent tier gains new event types, transport protocols, or configuration options.
- A state machine's `Result` shape or state names change (`Publication` states and the etag field
  are part of its contract).
- A decision helper's returned Hash keys change, because callers branch on them instead of on
  exceptions.

Review this reference at each minor or major release, and whenever an interface or dependency
boundary above changes. Update the affected diagram, its source link, and any impacted decision
record together. Read the source and its boundary specs before carrying forward a claim; check
the gemspec and CI separately for declared versus tested support. Run changed snippets and
follow the repository's documentation and code checks. Keep RFC status in the
[RFC index](rfc_index.md), not in a second coverage list here.

## See Also

- [agent.md](agent.md) -- agent tier guide: lifecycle, callbacks, and YAML configuration
- [transport.md](transport.md) -- transport layer: UDP, TCP, WebSocket, and transport selection
- [security.md](security.md) -- agent tier security model and production recommendations
- [extensions.md](extensions.md) -- SIP extension helpers and the subscription state machines
- [rfc_index.md](rfc_index.md) -- every relevant RFC with implementation status, source files, and
  known deviations
- [issue-tracker.md](agents/issue-tracker.md) -- GitHub issue tracker conventions for engineering
  skills
- [triage-labels.md](agents/triage-labels.md) -- triage label vocabulary
- [domain.md](agents/domain.md) -- domain doc layout and consumer rules
