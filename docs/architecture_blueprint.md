# RSIP Project Architecture Blueprint

> Generated: 2026-03-20
> Version: 0.6.1
> Language: Ruby (gem)
> RFC basis: RFC 3261 (SIP), RFC 3263 (DNS), RFC 3966 (tel URI), RFC 2782 (SRV), RFC 2396 (URI)

---

## Table of Contents

1. [Architectural Overview](#1-architectural-overview)
2. [Architecture Visualization](#2-architecture-visualization)
3. [Core Architectural Components](#3-core-architectural-components)
4. [Architectural Layers and Dependencies](#4-architectural-layers-and-dependencies)
5. [Data Architecture](#5-data-architecture)
6. [Cross-Cutting Concerns](#6-cross-cutting-concerns)
7. [Testing Architecture](#7-testing-architecture)
8. [Extension and Evolution Patterns](#8-extension-and-evolution-patterns)
9. [Blueprint for New Development](#9-blueprint-for-new-development)

---

## 1. Architectural Overview

RSIP is a Ruby gem that parses, builds, and processes SIP (Session Initiation Protocol) messages.
It intentionally does not aim for full RFC 3261 compliance; instead it prioritizes real-world
telecom correctness: carrier-grade routing fields (ANI, RN, NPDI, dial codes), tolerant parsing
of malformed or non-UTF-8 input, and compact-header support.

### Guiding Principles

- **Lazy-by-default parsing.** Header values are never parsed until first access. The `deep_parse`
  entry point is the only path that forces eager parsing.
- **Immutability on mutation.** URI and user modification returns a new object via `regenerate`
  -- the original is never mutated.
- **Pure state machines.** Transaction FSMs perform no I/O, spawn no threads, and communicate
  entirely through `Result` value objects containing an ordered `:actions` array.
- **Lenient / strict duality.** Every public parse boundary accepts an `:strict` option. Lenient
  mode (default) accepts any method, status code, and transport. Strict mode validates against
  RFC-specified lists and raises typed exceptions.
- **Indifferent access everywhere.** All option hashes and header maps use
  `with_indifferent_access` so string and symbol keys both work.
- **Namespace isolation.** All code lives under `RSIP::`. No top-level constants or methods.

### Two-Tier Architecture

The gem provides two tiers with different Ruby version requirements:

| Tier | Ruby | Entry point | Scope |
|------|------|-------------|-------|
| **Core** | `>= 2.4` | `require "rsip"` | Parsing, building, transactions, dialogs, proxy, auth, registrar |
| **Agent** | `>= 3.3` | `require "rsip/agent"` | Async I/O event loop, transport management, registration client |

The core tier has no async dependencies. The agent tier (`lib/rsip/agent/`) requires the `async` gem family (`async`, `async-io`, `async-websocket`, `io-event`) and is isolated from the core require path.

### Technology Stack

| Concern | Library |
|---|---|
| Indifferent hashes | activesupport `HashWithIndifferentAccess` |
| Blank/present predicates | activesupport `Object#blank?` |
| Extended hash coercion | hashie |
| JSON serialization | multi_json |
| DNS resolution | Ruby stdlib `resolv` + optional dnsresolver gem |
| Testing | RSpec 3 |
| Documentation | YARD |

---

## 2. Architecture Visualization

### 2.1 High-Level Subsystem Map

```
+----------------------------------------------------------+
|                       Callers                            |
|         (application code, proxy, UA, registrar)         |
+---------------------------+------------------------------+
                            |
                    RSIP::Message.parse
                    RSIP::Message.deep_parse
                    RSIP::Message.lazy_parse
                            |
           +----------------v----------------+
           |      RSIP::Message (module)     |  Entry point
           |  _normalize_line_endings        |
           |  _extract_heading               |
           |  _collect_headers               |
           |  _instantiate_message           |
           |  _validate_strict_message!      |
           |  _validate_grammar!             |
           +---+--------------------+--------+
               |                    |
     +---------v-----+    +---------v---------+
     | RSIP::Message |    | RSIP::Message     |
     | ::Parser      |    | ::Header          |
     | (regex-based) |    | (type registry +  |
     |               |    |  factory)         |
     +--+------+-----+    +--------+----------+
        |      |                   |
        |  +---v---+         +-----v------+
        |  |SIPURI |         |GenericHeader|
        |  |SIPUser|         |  subclasses|
        |  +-------+         +------------+
        |
   +----v------+         +-------------+
   |SIPRequest |         |SIPResponse  |
   | (RFC 7.1) |         | (RFC 7.2)   |
   +----+------+         +------+------+
        |                       |
        +----------+------------+
                   |
     +-------------v-----------+
     |    Protocol Layer       |
     |  Dialog  Transaction    |
     |  Proxy   Auth           |
     |  Registrar Grammar      |
     |  Resolver               |
     +-------------------------+
```

### 2.2 Parse-Time Data Flow

```
Raw SIP string (String)
        |
        v
_normalize_line_endings     (bare LF -> CRLF)
        |
        v
split on "\r\n\r\n"         (header block + body)
        |
        v
first_line -> Parser.parse_request_line OR parse_response_line
        |
        v
remaining lines -> Header.parse_line (creates typed GenericHeader objects)
   Via lines with multiple hops are expanded to one object per hop
   Continuation lines (RFC 7.3.1 folding) are rejoined first
        |
        v
SIPRequest.new / SIPResponse.new
   @headers_map built (O(1) lookup by canonical name)
   header values remain un-parsed
        |
        v
caller accesses header.parsed_value -> lazy parse executes
```

### 2.3 Transaction State Machine

```
InviteServer states:

   new -----> :proceeding ----send_response(1xx)----> :proceeding
               |                                          |
               |    send_response(2xx)                    |
               +------------------------------> :terminated
               |
               |    send_response(3xx-6xx)
               +-----> :completed <----+
               |         |             |
               |    timer_g fires (resend + restart G)
               |         |
               |    timer_h fires --------> :terminated
               |         |
               |    receive_request(ACK)
               +-----> :confirmed ----timer_i----> :terminated
```

---

## 3. Core Architectural Components

### 3.1 `RSIP::Message` (Entry Point Module)

**File:** `lib/rsip/message.rb`

**Purpose:** Public parse API. Orchestrates line normalization, heading extraction, header
collection, message instantiation, and optional strict/grammar validation.

**Key methods:**

| Method | Description |
|---|---|
| `.parse(data, options)` | Main entry point; returns SIPRequest or SIPResponse |
| `.lazy_parse(data, options)` | Alias for `.parse`; signals caller expects few header accesses |
| `.deep_parse(data, options)` | Parses then calls `force_parse!` to eagerly evaluate all headers |

**Design patterns:** `extend self` (module acts as a callable namespace), template method
(private `_*` helpers compose the parse pipeline).

**Constants:**
- `REQUIRED_SIP_VERSION = "2.0"`
- `REQUIRED_MESSAGE_HEADERS = %w[via to from call-id cseq]`

---

### 3.2 `RSIP::Message::Parser` (Regex Parser Module)

**File:** `lib/rsip/message/parser.rb`

**Purpose:** Stateless regex-based parsing of SIP Request-Lines, Status-Lines, URIs, and user
parts. Mixed into other modules via `include Header` and also used directly via `extend self`.

**Key methods:**

| Method | Returns |
|---|---|
| `.parse_request_line(data, options)` | `HashWithIndifferentAccess` with `:method`, `:uri`, `:version` |
| `.parse_response_line(data, options)` | `HashWithIndifferentAccess` with `:version`, `:status`, `:reason` |
| `.parse_uri(s, options)` | `SIPURI` or nil |
| `.parse_user(data)` | `SIPURI::SIPUser` or nil |
| `.parse_address_of_record(data)` | `SIPURI` extracted from AOR (name-addr or addr-spec) |
| `.value_to_sip_uri(value)` | Accepts nil, SIPURI, Hash, or String; returns SIPURI or nil |
| `.explode_string(code)` | Array of all prefixes (used for routing prefix matching) |

**Key constants:** `REQUEST_LINE_REGEXP`, `RESPONSE_LINE_REGEXP`, `URI_REGEXP`,
`URI_FROM_AOR_REGEXP`, `STRICT_REQUEST_METHODS`, `STRICT_URI_TRANSPORTS`.

---

### 3.3 `RSIP::Message::Header` (Header Registry Module)

**File:** `lib/rsip/message/headers/header.rb`

**Purpose:** Central registry of all SIP header types. Provides `STANDARD_FORMAT` and
`COMPACT_FORMAT` lookup tables mapping header names to typed subclasses, the `parse_line`
factory, and the `order_by_line_number` sorter.

**Key elements:**

| Element | Description |
|---|---|
| `STANDARD_FORMAT` | Hash mapping lowercase standard names to header classes |
| `COMPACT_FORMAT` | Hash mapping single-char compact names to header classes (v, f, t, m, i, c, l, e, k, s, u, x) |
| `.parse_line(line, options)` | Factory: returns a typed header or GenericHeader |
| `.order_by_line_number(headers)` | Sorts headers by original line position |

**All concrete header classes** are defined inside this module. Each overrides `self.parse_value`
(to return a `ParsedValue`) and `default_name` (canonical name string). Compact headers also
override `compact_name`.

**Supported header classes (partial list):** `ToHeader`, `FromHeader`, `ContactHeader`,
`ViaHeader`, `CallIDHeader`, `CSeqHeader`, `RouteHeader`, `RecordRouteHeader`,
`PAssertedIdentityHeader`, `PChargeInfoHeader`, `PPreferredIdentityHeader`,
`MaxForwardsHeader`, `ContentLengthHeader`, `ContentTypeHeader`, `AllowHeader`,
`ExpiresHeader`, `MinExpiresHeader`, `WWWAuthenticateHeader`, `AuthorizationHeader`,
`SessionExpiresHeader`, and `GenericHeader` (fallback).

---

### 3.4 `RSIP::Message::Header::GenericHeader` (Base Header Class)

**File:** `lib/rsip/message/headers/generic_header.rb`

**Purpose:** Base class for all typed header objects. Stores raw key and value; performs lazy
parse of the value on first access to `parsed_value`.

**Key attributes:** `key`, `value`, `line_number`, `parsed`, `format` ("standard" or "compact").

**Lazy parse contract:**
```ruby
header.parsed_value   # triggers self.class.parse_value(@value) on first call
header.parsed?        # true after first access or if pre-parsed value was supplied
```

---

### 3.5 `RSIP::Message::Header::ParsedValue` (Value Object)

**File:** `lib/rsip/message/headers/parsed_value.rb`

**Purpose:** Thin wrapper around the structured result of parsing a raw header value. Provides
`to_sip_uris` (extracts all SIPURI objects from the wrapped value) and `to_plain` (deep
conversion to plain Ruby types for serialization and testing).

---

### 3.6 `RSIP::Message::SIPURI` (URI Value Object)

**File:** `lib/rsip/message/sip_uri.rb`

**Purpose:** Represents a parsed SIP or tel URI (RFC 3261 Section 19.1). Stores all components
in `@attributes` (a `HashWithIndifferentAccess`). Provides telecom helpers (`rn`, `npdi`,
`npdi?`), host resolution helpers, and RFC 3261 Section 19.1.4 equality semantics.

**Key design point:** `regenerate(options)` returns a new `SIPURI` with applied overrides and
calls `build_full!` to reconstruct the full URI string. The receiver is never mutated.

**Inner class `SIPURI::SIPUser`:** Represents the user part and its parameters. Also immutable
via `regenerate`. Provides `dialcode(regexp)`, `prefix(regexp)`, `rn(regexp)`, `npdi`, `npdi?`.

---

### 3.7 `RSIP::Message::SIPRequest` (Request Domain Object)

**File:** `lib/rsip/message/sip_request.rb`

**Purpose:** Represents a parsed SIP request. Provides access to method, Request-URI, headers,
body, and telecom-specific helpers. Builds `@headers_map` (indifferent hash, keyed by canonical
lowercase name) at init for O(1) header lookup.

**Telecom helpers:** `ani`, `dialcode`, `rn`, `npdi`, `npdi?`, `prefix`. Each supports a
write accessor so the caller can override the extracted value without re-parsing.

**Key methods:**

| Method | Description |
|---|---|
| `headers_by_key(key)` | O(1) case-insensitive header lookup (handles compact names) |
| `sip_uris_by_key(key)` | Extracts all SIPURIs from headers matching key |
| `transaction_id` | "branch:method" string (RFC 17.2.3) |
| `build_sip_response(status, ...)` | Creates a SIPResponse copying mandatory headers |
| `force_parse!` | Eagerly evaluates all header values and request URI |
| `to_h` | Deep plain-Ruby hash representation |
| `to_sip_string(options)` | Serializes to raw SIP string; recalculates Content-Length |
| `self.build(method, uri, ...)` | Constructs a new SIPRequest from parts |

---

### 3.8 `RSIP::Message::SIPResponse` (Response Domain Object)

**File:** `lib/rsip/message/sip_response.rb`

**Purpose:** Represents a parsed SIP response. Mirrors SIPRequest in structure. Builds its own
`@headers_map`. Supports serialization, force-parse, and building new responses.

**Key constants:** `BASE_HEADER_KEYS = %w[to from call-id cseq via max-forwards]` -- the set
copied from a request when building an automatic response.

---

### 3.9 `RSIP::Dialog` (Dialog State Machine)

**File:** `lib/rsip/dialog.rb`

**Purpose:** RFC 3261 Section 12 dialog lifecycle. States: `:early`, `:confirmed`, `:terminated`.
Factory methods `from_uac` and `from_uas` construct dialogs from request/response pairs.

**Key methods:** `validate_in_dialog_request`, `route_request` (RFC 12.2.1.1 loose/strict
routing), `confirm!`, `terminate!`, `early?`, `confirmed?`, `terminated?`.

---

### 3.10 `RSIP::Transaction` (Transaction State Machines)

**Files:** `lib/rsip/transaction/`

**Four FSMs:** `InviteServer`, `InviteClient`, `NonInviteServer`, `NonInviteClient`. All follow
the same pure-FSM contract:

- Every state transition method returns `Result = Struct.new(:state, :actions)`.
- `:actions` is an ordered array of hashes: `{ type: :send_response, response: ... }`,
  `{ type: :start_timer, timer: Timer }`, `{ type: :cancel_timer, name: :timer_g }`, etc.
- No threads, no I/O, no external dependencies.
- `Timer` value objects carry `name` and `interval_ms`; callers schedule them.
- `Timers` module provides RFC 3261 Appendix A constants (T1, T2, T4, TIMER_A through TIMER_K).

**`Transaction::Layer`:** Registry keyed by `transaction_id` ("branch:method"). Creates, matches,
and removes transaction state machines. Thread safety is the caller's responsibility.

---

### 3.11 `RSIP::Proxy` (Proxy Helpers)

**Files:** `lib/rsip/proxy/`

| Sub-module | RFC Reference | Responsibility |
|---|---|---|
| `ViaHelper` | RFC 3261 s.16.4, 16.6, 16.7, 16.11 | Add/remove Via, validate top Via, decrement Max-Forwards |
| `StatelessForwarder` | RFC 3261 s.16 | Forward requests stateless; copy and modify headers |
| `ResponseContext` | RFC 3261 s.16.7 | Identify upstream target from Via chain |
| `TargetResolver` | RFC 3261 s.16.5 | Select next-hop URI using route set |
| `CancelGenerator` | RFC 3261 s.9.1 | Build a CANCEL request matching an INVITE |

All proxy methods treat input as immutable and return new objects.

---

### 3.12 `RSIP::Auth` (Digest Authentication)

**Files:** `lib/rsip/auth/`

| Class | Responsibility |
|---|---|
| `DigestChallenge` | Build a 401/407 WWW-Authenticate or Proxy-Authenticate challenge |
| `DigestResponse` | Validate or generate Authorization/Proxy-Authorization responses |

---

### 3.13 `RSIP::Registrar` (In-Memory SIP Registrar)

**File:** `lib/rsip/registrar.rb`

**Purpose:** RFC 3261 Section 10 binding store (AOR -> contact list with expiry times). Pure
in-memory, no I/O. Handles registration, de-registration (per-contact and wildcard), binding
queries, and 423 Interval Too Brief enforcement. Key constants: `DEFAULT_EXPIRES = 3600`,
`MIN_EXPIRES = 60`.

---

### 3.14 `RSIP::Message::Resolver` (RFC 3263 DNS Resolver)

**File:** `lib/rsip/message/resolver.rb`

**Purpose:** Implements RFC 3263 Section 4 transport-selection: NAPTR -> SRV -> A/AAAA
priority chain. Returns an ordered array of candidate hashes `{ transport:, host:, port:, source: }`.

**Backends:** `Backends::ResolvBackend` (Ruby stdlib `resolv`) and `Backends::DNSResolverBackend`
(optional dnsresolver gem). The `default_backend` method selects based on `:prefer_resolv_backend`
option.

---

### 3.15 `RSIP::Grammar` (ABNF Rule Registry)

**File:** `lib/rsip/grammar.rb` and `lib/rsip/grammar/sip_grammar.rb`

**Purpose:** Named ABNF rule registry backed by `PatternRule` objects (full-string-anchored
regexes). Provides `define_rule`, `rule`, and `validate` module methods. SIP-specific rules
(method, sip-version, addr-spec, etc.) are registered by `SIPGrammar`.

**Legacy combinators** (`Token`, `Choice`, `Sequence`, `Rule` with `consume`/`match?` APIs) are
retained in `lib/rsip/grammar/` for backward compatibility.

---

### 3.16 `RSIP::Message::Framing` (Message Framing Utilities)

**File:** `lib/rsip/message/framing.rb`

Constants `CRLF = "\r\n"` and `HEADER_BODY_SEPARATOR = "\r\n\r\n"` plus helpers:
`frame_headers`, `frame_body`, and `validate_framing` (structural integrity check).

---

### 3.17 `RSIP::Message::Body` (Body Wrapper)

**File:** `lib/rsip/message/body.rb`

Wraps the raw body string with MIME type interpretation. Default content type for INVITE requests
and 200 OK responses is `application/sdp` per RFC 3261 Section 7.4.1.

---

### 3.18 `RSIP::SDP` (SDP Wrapper)

**File:** `lib/rsip/sdp.rb`

Thin wrapper around an SDP body string providing field accessors for common SDP lines
(v=, o=, s=, c=, t=, m=, a=).

---

## 4. Architectural Layers and Dependencies

```
Layer 0 - Root namespace
  RSIP (response codes, FQDN helpers)

Layer 1 - Parsing infrastructure
  RSIP::Message::Parser          (stateless, no external deps besides Header)
  RSIP::Message::Header          (registry + factory, depends on Parser and GenericHeader)
  RSIP::Message::Header::GenericHeader
  RSIP::Message::Header::ParsedValue
  RSIP::Message::SIPURI / SIPUser

Layer 2 - Domain objects
  RSIP::Message                  (depends on Parser, Header, SIPRequest, SIPResponse)
  RSIP::Message::SIPRequest      (depends on Parser, Header, SIPURI)
  RSIP::Message::SIPResponse     (depends on Header, SIPURI)
  RSIP::Message::Body
  RSIP::Message::Framing

Layer 3 - Protocol modules
  RSIP::Dialog                   (depends on SIPRequest, SIPResponse)
  RSIP::Transaction::*           (depends on SIPRequest, SIPResponse, Timer)
  RSIP::Proxy::*                 (depends on SIPRequest, SIPResponse, Header)
  RSIP::Auth::*                  (depends on SIPRequest, SIPResponse, Header)
  RSIP::Registrar                (depends on SIPRequest, SIPResponse, Header)
  RSIP::Grammar                  (no runtime deps on SIP objects)

Layer 4 - Infrastructure
  RSIP::Message::Resolver        (depends on Parser, SIPURI, DNS backends)
  RSIP::Resolver::*              (SRV resolver, transport selector, failover cache)
  RSIP::ResponseCode             (standalone lookup table)
```

**Dependency rules:**
- Layers depend only on equal or lower layers.
- No layer 3 module imports another layer 3 module directly.
- All external library calls (`activesupport`, `hashie`, `resolv`) are constrained to layers 0-2
  and the resolver infrastructure.

---

## 5. Data Architecture

### 5.1 Domain Model Structure

```
SIPRequest / SIPResponse
  @data        String        raw message
  @heading     Hash          first-line fields (indifferent access)
  @headers     Array         GenericHeader objects (insertion order)
  @headers_map Hash          canonical-name -> [GenericHeader, ...] (O(1) lookup)

GenericHeader
  @key         String        raw header name
  @value       String        raw header value
  @line_number Integer       position in original message
  @format      String        "standard" | "compact"
  @parsed_value ParsedValue  nil until first access

ParsedValue
  @object      Object        SIPURI | Hash | Array | Integer | String

SIPURI
  @attributes  Hash (indifferent)
    :schema    String
    :user      SIPUser | nil
    :password  String
    :host      String
    :port      Integer | nil
    :params    Hash
    :headers   Hash
    :full      String

SIPURI::SIPUser
  @attributes  Hash (indifferent)
    :user      String
    :params    Hash
    :full      String
```

### 5.2 Header Lookup Pattern

Headers are stored twice: in `@headers` (ordered array for serialization) and in `@headers_map`
(hash for O(1) lookup). The map is built once at initialization. Compact names are resolved to
their canonical names in the map.

```ruby
# Canonical (case-insensitive) lookup:
request.headers_by_key("via")    # => [ViaHeader, ViaHeader, ...]
request.headers_by_key("v")      # => same (compact handled in init_headers_map)
```

### 5.3 Lazy vs. Eager Parsing

```ruby
# Lazy (default) -- header values are un-parsed:
msg = RSIP::Message.parse(raw)
msg.headers.first.parsed?       # => false
msg.headers.first.parsed_value  # triggers parse NOW, returns ParsedValue
msg.headers.first.parsed?       # => true

# Eager -- all values parsed immediately:
msg = RSIP::Message.deep_parse(raw)
msg.headers.first.parsed?       # => true (already done)
msg.fully_parsed?               # => true
```

### 5.4 URI Immutability

```ruby
original = Parser.parse_uri("sip:alice@example.com")
modified = original.regenerate(host: "proxy.example.com", merge_params: { lr: nil })
# original unchanged; modified is a new SIPURI with build_full! already called
```

---

## 6. Cross-Cutting Concerns

### 6.1 Error Handling

Three exception classes, all in `lib/rsip/exceptions.rb`:

| Class | When to raise |
|---|---|
| `RSIP::SIPError` | General domain failures: bad message type, invalid dialog state, forwarding blocked |
| `RSIP::SIPParserError` | Malformed message that cannot be recovered from |
| `RSIP::RFCABNFError` | Grammar violation in strict + validate_grammar mode only |

**Convention:** Lenient parse paths return `nil` on failure (never raise). Strict paths raise
`SIPError` or `SIPParserError`. Grammar violations in lenient mode are collected but not raised.

### 6.2 Input Validation

- **Encoding:** `Parser.parse_uri` and `parse_uri_from_address_of_record` normalize to UTF-8
  with `invalid: :replace, undef: :replace` before matching. Non-UTF-8 input never raises.
- **Line endings:** `Message._normalize_line_endings` converts bare LF to CRLF without
  doubling existing CRLF (RFC 3261 s.7.1 requires CRLF; real-world payloads often have bare LF).
- **Strict content-length:** In strict mode, `_validate_content_length!` checks that the
  declared Content-Length matches the body bytesize exactly.
- **Strict CSeq:** In strict mode, `_validate_cseq_for_request!` checks the CSeq method matches
  the request method.

### 6.3 Lenient / Strict API Pattern

```ruby
# Lenient (default):
RSIP::Message.parse(raw)               # accepts any method, transport, status code

# Strict:
RSIP::Message.parse(raw, strict: true) # validates method against STRICT_REQUEST_METHODS
                                        # validates transport against STRICT_URI_TRANSPORTS
                                        # validates status code range 100-699
                                        # validates Content-Length and CSeq

# Grammar validation (additive):
RSIP::Message.parse(raw, validate_grammar: true)               # collect violations, don't raise
RSIP::Message.parse(raw, strict: true, validate_grammar: true) # raise RFCABNFError on first
```

### 6.4 Indifferent Access

All option hashes, header maps, heading hashes, and URI attribute hashes use
`with_indifferent_access`. This is enforced at every public API boundary:
```ruby
options = (options || {}).with_indifferent_access
```

### 6.5 CRLF Semantics

`"\r\n"` is used in all parsing and serialization paths. `Framing::CRLF` and
`Framing::HEADER_BODY_SEPARATOR` are the canonical constants. The serialization methods
(`to_sip_string`, `SIPRequest.serialize_sip`, `SIPResponse.build`) always join with `"\r\n"`
and append `"\r\n\r\n"`.

---

## 7. Testing Architecture

### 7.1 Test Suite Organization

```
spec/
  spec_helper.rb          RSpec config (random order, both should/expect syntax)
  lib/
    rsip/
      message/            Unit tests for parser, headers, URI, request, response
      transaction/        State machine tests for all four FSMs
      proxy/              Proxy helper tests
      auth/               Digest auth tests
      grammar/            Grammar combinator tests
      ...
  support/
    blueprints.rb         Realistic SIP fixture strings (INVITE, INVITE_WITH_COMPACT_HEADERS, REDIRECT)
    sipit/                RFC 4475 (SIP Torture Tests) fixture files (test1.txt - test42.txt)
    sipit/fixture_manifest.yml  Data-driven fixture selection manifest
```

### 7.2 Testing Conventions

- **Both `should` and `expect` syntax** are configured in `spec_helper.rb`. Match the style of
  the surrounding file.
- **Realistic fixtures** from `spec/support/blueprints.rb` cover compact headers, multi-Via,
  P-headers, and SDP bodies. Use these for message-level tests.
- **SIPIT torture tests** are selected via `fixture_manifest.yml`, not hardcoded index numbers.
- **Transaction FSM tests** assert on the `Result.actions` array contents; they do not perform
  any I/O.
- **Dialog tests** use `from_uac` / `from_uas` factory methods with fixture requests and responses.
- **Randomized order** is always active. Tests must be order-independent.

### 7.3 Test Boundaries

| Layer | Test type | Scope |
|---|---|---|
| Parser / Header | Unit | Single regex, single header class, single URI component |
| SIPRequest / SIPResponse | Unit | Full parse of a fixture string; header access; serialization round-trip |
| Transaction FSMs | Unit | State transitions via public methods; action array assertions |
| Dialog | Unit | Factory construction; validate_in_dialog_request; route_request; state transitions |
| Proxy helpers | Unit | Via manipulation; Max-Forwards; immutability of inputs |
| Resolver | Unit (DNS mocked) | Transport selection; NAPTR/SRV/A priority |
| Registrar | Unit (in-memory) | Registration lifecycle; 423 threshold; wildcard |
| SIPIT torture | Integration | Parser tolerance of RFC 4475 edge cases |

---

## 8. Extension and Evolution Patterns

### 8.1 Adding a New Header Type

1. Define a subclass of `GenericHeader` inside `RSIP::Message::Header` in
   `lib/rsip/message/headers/header.rb`.
2. Override `self.parse_value(v, options)` to return a `ParsedValue`.
3. Override `default_name` to return the canonical header name.
4. If a compact form exists, override `compact_name`.
5. Add the lowercase canonical name to `STANDARD_FORMAT`.
6. If a compact form exists, add it to `COMPACT_FORMAT`.
7. Add RSpec coverage in `spec/lib/rsip/message/headers_spec.rb` or a new file.

```ruby
# Example skeleton:
class MyCustomHeader < GenericHeader
  def self.parse_value(v, _options = {})
    return unless v
    ParsedValue.new(v.strip)
  end

  def default_name
    "My-Custom"
  end
end

STANDARD_FORMAT["my-custom"] = MyCustomHeader
```

### 8.2 Adding a New Transaction FSM

1. Create `lib/rsip/transaction/new_type.rb` following the `InviteServer` pattern:
   - Define `Result = Struct.new(:state, :actions, keyword_init: true)`.
   - Implement `initialize`, `construction_result`, `initial_timers`,
     `receive_request` / `receive_response`, `send_response` / `send_request`,
     `timer_fired`, and `transport_error`.
   - Every method must return a `Result`.
2. Add `require_relative` to `lib/rsip/transaction.rb`.
3. Update `Transaction::Layer#create_client` or `#create_server` selection logic.
4. Add specs in `spec/lib/rsip/transaction/`.

### 8.3 Adding a New Proxy Helper

1. Create `lib/rsip/proxy/new_helper.rb` using `extend self` and treating all inputs as
   immutable (return new request/response objects, never mutate).
2. Add `require_relative` to `lib/rsip/proxy.rb`.
3. Add specs in `spec/lib/rsip/proxy/`.

### 8.4 Adding a Grammar Rule

```ruby
# In lib/rsip/grammar/sip_grammar.rb or your own initializer:
RSIP::Grammar.define_rule(
  :my_token,
  /[a-zA-Z0-9\-]+/,
  "my-token = 1*(alphanum / \"-\")"
)

# Usage:
RSIP::Grammar.validate(:my_token, "hello-world")   # => true
RSIP::Grammar.rule(:my_token).match("hello-world") # => MatchData
```

### 8.5 Integrating a New DNS Backend

1. Create a class under `RSIP::Message::Resolver::Backends::` that inherits from
   `Backends::Backend`.
2. Implement `lookup_naptr(domain)`, `lookup_srv(name)`, `lookup_a(domain)`,
   `lookup_aaaa(domain)` -- each returns an array of record hashes.
3. Pass an instance as `backend:` option to `Resolver.resolve`.

### 8.6 Modifying the Parse Pipeline

The private `_*` helpers in `RSIP::Message` map 1:1 to pipeline stages. To add a new
validation step:

1. Add a private method `_validate_my_check!(message, options)`.
2. Call it from `parse` after `_validate_grammar!`.
3. Guard on options so it is opt-in (e.g., `return unless options[:my_check]`).

---

## 9. Blueprint for New Development

### 9.1 Development Workflow

For a **new protocol feature** (e.g., a new RFC extension):
1. Determine the correct layer (parser change, header type, or protocol module).
2. Write failing specs first (RSpec, edge cases: compact headers, invalid input, strict mode).
3. Implement the change in the appropriate file.
4. Verify the existing test suite still passes: `bundle exec rspec`.
5. Run `bundle exec yard doc` to verify zero YARD warnings.

For a **new message helper**:
1. Add the method to `SIPRequest` or `SIPResponse` (or both) as a telecom helper.
2. Add a write accessor to support override injection.
3. Cover in `spec/lib/rsip/message/sip_request_spec.rb`.

For a **new parse option**:
1. Add the key to `options` handling in `RSIP::Message.parse`.
2. Gate the behavior behind `options[:new_key]`.
3. Preserve the lenient default (no behavior change when the key is absent).

### 9.2 Implementation Templates

**New header class:**
```ruby
class XMyHeader < GenericHeader
  # @param v [String, nil] raw header value
  # @return [ParsedValue] wrapping the parsed result
  def self.parse_value(v, _options = {})
    return unless v
    # Parse v here; return ParsedValue.new(result)
    ParsedValue.new(v)
  end

  # @return [String] "X-My-Header"
  def default_name
    "X-My-Header"
  end
end
STANDARD_FORMAT["x-my-header"] = XMyHeader
```

**New transaction state machine result:**
```ruby
Result.new(
  state:   @state,
  actions: [
    { type: :send_response, response: the_response },
    { type: :start_timer,   timer: Timer.new(name: :timer_x, interval_ms: Timers::T1) }
  ]
)
```

**New proxy helper method:**
```ruby
def my_proxy_action(request, option:)
  new_headers = request.headers.dup
  # Modify new_headers (never mutate request.headers)
  RSIP::Message::SIPRequest.build(
    request.method,
    request.heading[:uri],
    "2.0",
    new_headers,
    request.body
  )
end
```

### 9.3 Common Pitfalls

| Pitfall | Correct pattern |
|---|---|
| Mutating a SIPRequest's headers array in place | Build a new SIPRequest via `.build` |
| Calling `header.parsed_value.object` without nil check | Check `parsed_value&.object` |
| Accessing URI params for headers whose host has no `@` sign | Check both `uri.params` and `uri.user.params` (parser places params in `user.params` when no `@` is present) |
| Hardcoding CRLF as `"\n"` | Use `Framing::CRLF` or `"\r\n"` |
| Using single-quoted strings in new files alongside double-quoted neighbors | Match the file's existing style |
| Assuming `headers_by_key` returns nil | It always returns an Array (may be empty) |
| Registering a compact header name in `STANDARD_FORMAT` instead of `COMPACT_FORMAT` | Single-char compact names go in `COMPACT_FORMAT` only |
| Adding a dev tool (pry, byebug) to gemspec runtime deps | Use `add_development_dependency` or `Gemfile` group `:development` only |
| Calling `force_parse!` then modifying `@headers` | `@headers_map` is built at init and is not rebuilt; add headers before construction or rebuild the map |
| Writing tests that depend on fixture file index numbers | Use `spec/support/sipit/fixture_manifest.yml` for SIPIT fixture selection |

---

## Keeping This Blueprint Current

This document should be updated whenever:

- A new header type is registered in `STANDARD_FORMAT` or `COMPACT_FORMAT`.
- A new protocol module is added under `RSIP::` (e.g., a new RFC extension).
- A new parse option is added to `RSIP::Message.parse`.
- The transaction state machine contract changes (Result structure, action types, timer names).
- The error class hierarchy in `lib/rsip/exceptions.rb` changes.
- A new runtime dependency is added to `rsip.gemspec`.

Run `bundle exec rspec` and `bundle exec yard doc` after any change to `lib/` before committing.

## See Also

- [agent.md](agent.md) -- agent tier guide: lifecycle, callbacks, and YAML configuration
- [transport.md](transport.md) -- transport layer: UDP, TCP, WebSocket, and transport selection
- [security.md](security.md) -- agent tier security model and production recommendations
