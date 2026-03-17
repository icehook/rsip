# RFC 3261/3263 Implementation - GitHub Issues Roadmap

This document outlines all GitHub issues to be created for the RFC 3261/3263 implementation plan. Issues are organized by phase and version.

---

## v0.3.0: ABNF Grammar Foundation

### Issue: [RFC 3261] ABNF Token Definition System

**ID**: grammar-001  
**Priority**: High  
**Effort**: Medium (~200 LOC)  
**Blocks**: grammar-002, grammar-003  
**Labels**: `rfc-3261`, `grammar`, `v0.3.0`

Create a modular ABNF token/rule definition system to enable runtime validation of SIP messages against RFC 3261 Section 25 grammar rules.

Create these classes in `lib/rsip/grammar/`:

- `RSIP::Grammar::Token` - represents a single ABNF token (e.g., "INVITE", WSP, CRLF)
- `RSIP::Grammar::Rule` - a named rule with matches (e.g., `Request = Request-Line ...`)
- `RSIP::Grammar::Choice` - alternation (|) combinator
- `RSIP::Grammar::Sequence` - concatenation combinator

References: RFC 3261 Section 25, RFC 2234

---

### Issue: [RFC 3261] Implement ABNF Grammar Rules

**ID**: grammar-002  
**Priority**: High  
**Effort**: High (~350 LOC)  
**Depends on**: grammar-001  
**Blocks**: grammar-003  
**Labels**: `rfc-3261`, `grammar`, `v0.3.0`

Port RFC 3261 Section 25 ABNF grammar rules into Ruby definitions using the ABNF system created in grammar-001.

Implement core message structure rules:

- Request/Response structure (Request-Line, Status-Line)
- Method validation (INVITE, ACK, BYE, CANCEL, REGISTER, etc.)
- Status-Code validation (3-digit codes with reason phrases)
- SIP-Version (SIP/2.0)
- Header structure and compact form mapping

References: RFC 3261 Section 25, RFC 3261 Section 7.3.3

---

### Issue: [RFC 3261] Add Grammar Validation to Parser

**ID**: grammar-003  
**Priority**: Medium  
**Effort**: Small (~100 LOC)  
**Depends on**: grammar-001, grammar-002  
**Labels**: `rfc-3261`, `grammar`, `v0.3.0`, `backward-compatible`

Integrate RFC 3261 ABNF grammar validation into `RSIP::Message.parse()` with lenient default and strict opt-in mode.

- Add `:validate_grammar => true` option to `Message.parse(message_string, options)`
- Lenient mode (default): validation skipped; parsing continues even if grammar is invalid
- Strict mode (`:strict => true`): raises `RSIP::RFCABNFError` if grammar rules are violated
- All existing tests pass
- New grammar validation specs added

References: RFC 3261 Section 25

---

## v0.3.5: Message Framing & DNS Foundation

### Issue: [RFC 3261] Implement Section 7.5 Message Framing

**ID**: frame-001  
**Priority**: High  
**Effort**: Medium (~150 LOC)  
**Blocks**: frame-002  
**Labels**: `rfc-3261`, `message-framing`, `v0.3.5`

Implement RFC 3261 Section 7.5 message framing rules for proper header and body formatting.

Create `RSIP::Message::Framing` module with:

- `frame_headers(headers)` → CRLF-delimited header string
- `frame_body(body_content, content_length)` → validates body matches Content-Length
- `validate_framing(raw_message)` → check message structure: CRLF semantics, header/body separation

Requirements:

- Request-Line / Response-Line CRLF termination
- Header field CRLF termination
- Empty line separator (CRLF CRLF) between headers and body
- Body exact length per Content-Length header
- Preserve header order (important for dialog state)

References: RFC 3261 Section 7.5, RFC 3261 Section 7.4.2, RFC 3261 Section 12.2

---

### Issue: [RFC 3261] Complete Message Serialization

**ID**: frame-002  
**Priority**: High  
**Effort**: Medium (~120 LOC)  
**Depends on**: frame-001  
**Labels**: `rfc-3261`, `message-framing`, `v0.3.5`, `serialization`

Implement bidirectional serialization for SIPRequest and SIPResponse to enable message round-tripping: `parse(serialize(X)) == X`.

Add methods:

- `SIPRequest#to_sip_string(options = {})` - Returns complete SIP request string
- `SIPResponse#to_sip_string(options = {})` - Returns complete SIP response string

Requirements:

- Round-trip test: `parse(serialize(msg))` produces equivalent message
- Header order preserved (critical for dialog state)
- Body serialization respects Content-Length
- Compact header forms serialized correctly
- Optional body/SDP serialization
- Performance: <5ms for typical INVITE message

References: RFC 3261 Section 7, RFC 3261 Section 7.5, RFC 3261 Section 12.2

---

### Issue: [RFC 3263] Implement Transport Selection (NAPTR/SRV)

**ID**: dns-001  
**Priority**: High  
**Effort**: High (~250 LOC)  
**Blocks**: dns-002, dns-003  
**Labels**: `rfc-3263`, `dns-resolution`, `v0.3.5`

Implement RFC 3263 Section 4.1 transport selection algorithm using NAPTR and SRV DNS records.

Transport selection algorithm per RFC 3263 Section 4.1:

1. Check URI transport parameter (e.g., `sip:...;transport=tcp`)
2. Check numeric IP with explicit port
3. Perform NAPTR query for domain (services: SIP+D2U, SIP+D2T, SIP+D2S)
4. Fall back to SRV query if no NAPTR
5. Fall back to numeric IP:5060

Create `RSIP::Resolver::TransportSelector` with:

- `select_transport(uri, supported_transports)` → returns {transport, port, servers}

References: RFC 3263 Section 4.1, RFC 3263 Section 4.2, RFC 2782, RFC 2915

---

### Issue: [RFC 3263] Implement SRV Resolution with Priority/Weight

**ID**: dns-002  
**Priority**: High  
**Effort**: Medium (~150 LOC)  
**Depends on**: dns-001  
**Blocks**: dns-003  
**Labels**: `rfc-3263`, `dns-resolution`, `v0.3.5`

Implement RFC 3263 Section 4.2 and RFC 2782 SRV record resolution with proper priority and weight ordering.

SRV resolution per RFC 2782:

- Query `_sip._tcp.example.com`, `_sip._udp.example.com`, etc based on transport
- Sort results by priority (lower is preferred)
- Round-robin across equal-priority records by weight
- Weighted selection algorithm per RFC 2782

Create `RSIP::Resolver::SRVResolver` with:

- `resolve_srv(service_name, domain)` → sorted array of [host, port, priority, weight]

References: RFC 3263 Section 4.2, RFC 2782

---

### Issue: [RFC 3263] Implement Failover Cache (Section 5)

**ID**: dns-003  
**Priority**: Medium  
**Effort**: Medium (~120 LOC)  
**Depends on**: dns-001, dns-002  
**Labels**: `rfc-3263`, `dns-resolution`, `v0.3.5`

Implement RFC 3263 Section 5 backup server selection and caching for failover scenarios.

Failure tracking per RFC 3263 Section 5:

- When a server fails (connection error, timeout, 5xx response), mark as unavailable
- Cache TTL: Failed server excluded from selection for TTL period (default: 30 seconds)
- Next server: On failure, auto-select next server from SRV list
- Restore on success: Mark server as available after successful transaction

Create `RSIP::Resolver::FailoverCache` with:

- `mark_success(server_id)` - Remove server from failure cache
- `mark_failure(server_id, reason)` - Record failure timestamp
- `get_next_server(servers_from_dns)` - Return first available server
- `available?(server_id)` - Check if server is available

References: RFC 3263 Section 5

---

## v0.4.0: Complete Messaging & Dialog State

### Issue: [RFC 3261] Expand Request Methods & Helpers

**ID**: methods-001  
**Priority**: Medium  
**Effort**: Small (~50 LOC)  
**Labels**: `rfc-3261`, `request-methods`, `v0.4.0`

Expand RFC 3261 request method support with method-specific processing helpers for telecom use cases.

Changes:

1. Expand `STRICT_REQUEST_METHODS` constant in Parser with all 12 core + extension methods
2. Add predicate methods to SIPRequest: `invite?`, `ack?`, `bye?`, etc.
3. Add RFC-specific helpers:
   - `invite_target()` - Request-URI for INVITE (RFC 3261 Section 8.1.1.1)
   - `transaction_id()` - Compute from CSeq/Via for matching

Methods: INVITE, ACK, BYE, CANCEL, REGISTER, OPTIONS, PRACK, SUBSCRIBE, NOTIFY, MESSAGE, REFER, UPDATE, INFO, PUBLISH

References: RFC 3261 Section 3, RFC 3261 Section 8/13/15

---

### Issue: [RFC 3261] Implement Response Code Semantics

**ID**: responses-001  
**Priority**: Medium  
**Effort**: Medium (~180 LOC)  
**Labels**: `rfc-3261`, `response-codes`, `v0.4.0`

Implement RFC 3261 response code semantics with proper categorization and validation per RFC 3261 Section 7.2.

Create `RSIP::ResponseCode` enum with methods:

- `category` → "provisional" | "success" | "redirect" | "client_error" | "server_error" | "global_failure"
- `reason_phrase` → canonical RFC phrase
- `can_fork?` → whether request can fork on this response
- `affects_dialog?` → whether response affects dialog state
- Predicate methods: `provisional?`, `success?`, etc.

Response codes per RFC 3261:

- **1xx** (Provisional): 100, 180, 181, 182, 183
- **2xx** (Success): 200, 202
- **3xx** (Redirection): 300, 301, 302, 305, 380
- **4xx** (Client Error): 400-499
- **5xx** (Server Error): 500-513
- **6xx** (Global Failure): 600-606

References: RFC 3261 Section 7.2, RFC 3261 Sections 8.1.3.1-8.1.3.7, RFC 3261 Section 16.7

---

### Issue: [RFC 3261] Complete Standard Header Set

**ID**: headers-001  
**Priority**: High  
**Effort**: Medium (~200 LOC)  
**Labels**: `rfc-3261`, `headers`, `v0.4.0`

Verify and complete all 31 RFC 3261 Section 7.3.3 standard header class implementations with proper parsing and validation.

Verify all 31 headers have:

- Dedicated header classes in `lib/rsip/message/headers/header.rb`
- `parse_value(string, options)` method returning structured object
- Compact forms mapped correctly (f↔From, t↔To, v↔Via, m↔Contact, i↔Call-ID, etc.)

Headers: To, From, Via, Contact, Route, Record-Route, CSeq, Call-ID, Content-Type, Content-Length, Max-Forwards, Expires, Date, Allow, Accept, Accept-Encoding, Accept-Language, User-Agent, Server, Warning, Reply-To, Require, Proxy-Require, Unsupported, Supported, WWW-Authenticate, Authorization, Proxy-Authenticate, Proxy-Authorization, Retry-After, Subject, Content-Encoding

References: RFC 3261 Section 7.3.3

---

### Issue: [RFC 3261] Implement Message Body Handling

**ID**: body-001  
**Priority**: Medium  
**Effort**: Medium (~150 LOC)  
**Labels**: `rfc-3261`, `message-body`, `v0.4.0`

Implement RFC 3261 Section 7.4 message body handling with Content-Type and Content-Length validation.

Create `RSIP::Message::Body` class with:

- `content` → raw body content
- `content_type` → parsed MIME type
- `length` → byte length of content
- `validate_against_header(content_length_header)` → check body.length == Content-Length value
- `multipart?` → true if content_type.type == "multipart"
- `parse_multipart()` → parse boundaries if multipart

Requirements:

- Content-Type interpretation: MIME type determines body format
- Content-Length match: Body octets MUST match Content-Length header
- Multipart support: MIME multipart bodies (RFC 2046)
- Default type: application/sdp for INVITE/200

References: RFC 3261 Section 7.4, RFC 3261 Section 7.4.2, RFC 2046

---

### Issue: [RFC 3261] Add Basic SDP Parsing Support

**ID**: body-002  
**Priority**: Low  
**Effort**: Medium (~120 LOC)  
**Depends on**: body-001  
**Labels**: `rfc-3261`, `sdp`, `v0.4.0`, `low-priority`

Add minimal SDP (Session Description Protocol) parsing to extract media codecs and call routing information from message bodies.

Create `RSIP::SDP` class with:

- `media_lines()` → array of media lines
- `codecs_for_media(media_type)` → extract codec RTP payload types for media
- `extract_codecs()` → all codecs across all media lines
- `media_types()` → e.g., ["audio", "video"]
- `connection_info()` → c= line connection address

Focus: Minimal parsing for call routing use cases, NOT full SDP spec compliance.

References: RFC 3261 Section 13.2.1, RFC 4566, RFC 2327

---

### Issue: [RFC 3261] Implement Dialog State Machine

**ID**: dialog-001  
**Priority**: Medium  
**Effort**: Medium (~200 LOC)  
**Labels**: `rfc-3261`, `dialog-state`, `v0.4.0`

Implement RFC 3261 Section 12 dialog state machine for tracking dialog lifecycle and validating in-dialog requests.

Create `RSIP::Dialog` class for:

- Dialog ID (Call-ID + local/remote tag pair) per RFC 3261 Section 12.1.2
- Dialog state (early / confirmed / terminated)
- CSeq tracking for increment validation (RFC 3261 Section 12.2.2)
- Route set (from Record-Route headers, RFC 3261 Section 12.2.1)
- Remote target URI (from Contact header, RFC 3261 Section 12.2.1.1)

Methods:

- `validate_in_dialog_request(request)` - Validate CSeq/tags per RFC 3261 Section 12.2.2
- `route_request(request)` - Route via route set + remote target URI
- State transitions: early → confirmed → terminated

References: RFC 3261 Section 12, RFC 3261 Section 12.1, RFC 3261 Section 12.2

---

### Issue: [RFC 3261] Dialog Request Routing & Validation

**ID**: dialog-002  
**Priority**: Medium  
**Effort**: Medium (~150 LOC)  
**Depends on**: dialog-001  
**Labels**: `rfc-3261`, `dialog-state`, `v0.4.0`

Implement dialog request routing and validation per RFC 3261 Section 12 for in-dialog request processing.

Add to `RSIP::Dialog`:

- `validate_in_dialog_request(request)` - Check To tag, From tag, Call-ID, CSeq, max-forwards
- `apply_route_set(request)` - Apply record route logic per RFC 3261 Section 12.2.1
- `detect_and_prevent_loops(request)` - Check max-forwards and via-branch
- `can_handle_method?(method)` - BYE only in confirmed state

Validation rules per RFC 3261 Section 12.2.2:

- To tag MUST match dialog's remote tag
- From tag MUST match dialog's local tag
- Call-ID MUST match
- CSeq number MUST be > previous
- Max-Forwards MUST be > 0
- Method legality: BYE only in confirmed state

References: RFC 3261 Section 12.2, RFC 3261 Section 12.2.1, RFC 3261 Section 12.2.2, RFC 3261 Section 6.37, RFC 3261 Section 15

---

## GitHub Issue Creation Template

For each issue, use this template:

```
Title: [Issue Title]
Labels: [label1, label2, ...]
Priority: [High/Medium/Low]
Effort: [Small/Medium/High] (~LOC)
Depends on: [issue-001, issue-002] (if applicable)
Blocks: [issue-003, issue-004] (if applicable)

Body: [Copy description from this document]
```

---

## Quick Reference: Dependency Graph

```
v0.3.0 (ABNF Grammar Foundation)
├── grammar-001 ✓
├── grammar-002 (depends on: grammar-001)
└── grammar-003 (depends on: grammar-001, grammar-002)

v0.3.5 (Message Framing & DNS Foundation)
├── frame-001 ✓
├── frame-002 (depends on: frame-001)
├── dns-001 ✓
├── dns-002 (depends on: dns-001)
└── dns-003 (depends on: dns-001, dns-002)

v0.4.0 (Complete Messaging & Dialog State)
├── methods-001 (independent)
├── responses-001 (independent)
├── headers-001 (independent)
├── body-001 (independent)
├── body-002 (depends on: body-001)
├── dialog-001 (independent)
└── dialog-002 (depends on: dialog-001)
```

---

## Summary

- **Total Issues**: 15
- **v0.3.0**: 3 issues
- **v0.3.5**: 5 issues  
- **v0.4.0**: 7 issues
- **Total LOC**: ~2,400 (expanding lib/ from ~1,845 to ~4,200)
- **Expected Test Coverage**: >90%
- **Test Suite Growth**: 607 → 900+ specs

---

## Notes

- All issues preserve backward compatibility
- Lenient parsing (default) + strict validation (opt-in) philosophy maintained
- No breaking API changes
- Timeline assumes one developer, 40 hrs/week
- Consider reaching out to author (<klarrimore@icehook.com>) before major refactors
