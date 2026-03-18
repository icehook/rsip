# Overview

## 0.3.0

### Added

* `bin/console` -- interactive Pry-based REPL (falls back to IRB) with pre-parsed sample messages (`invite`, `compact`, `redirect`), raw SIP string constants, and console helpers (`parse`, `sip_pp`, `resolve`, `response_codes`, `help`); start with `bundle exec bin/console`
* `SIPRequest#parsed_body` -- returns an `RSIP::Message::Body` wrapping the raw body with MIME type interpretation; defaults to `application/sdp` for INVITE requests without a `Content-Type` header (RFC 3261 Section 7.4.1); returns `nil` when the body is empty
* `SIPRequest#sdp` -- returns an `RSIP::SDP` wrapper for the raw body (RFC 4566/RFC 2327), exposing `media_types`, `codecs_for_media`, `extract_codecs`, and `connection_info`; returns `nil` when no body is present
* `RSIP::SDP` -- minimal RFC 4566 SDP parser targeting call routing use cases: `m=` media line parsing, RTP payload type extraction, and session-level `c=` connection address extraction
* `RSIP::ResponseCode` -- wraps a SIP status code integer with RFC 3261 Section 7.2 category semantics (`category`, `reason_phrase`) and predicate methods (`provisional?`, `success?`, `redirect?`, `client_error?`, `server_error?`, `global_failure?`, `can_fork?`, `affects_dialog?`)
* `RSIP::Grammar` -- ABNF grammar rule registry with `define_rule`, `rule`, and `validate` APIs; `RSIP::Grammar::RULES` is a hash of named `PatternRule` instances each backed by a full-string-anchored `Regexp`; RFC 3261 / RFC 2234 rules registered in `RSIP::Grammar::SIPGrammar`
* `RSIP::Message::Resolver` -- RFC 3263 DNS-based SIP server location (NAPTR, SRV, A/AAAA) with `:supported_transports`, `:backend`, and `:prefer_resolv_backend` options
* `RSIP::Resolver::SRVResolver` -- RFC 2782 SRV record resolution with priority/weight ordering; `resolve_srv(service_name, domain)` returns `[host, port, priority, weight]` tuples
* `RSIP::Resolver::FailoverCache` -- RFC 3263 Section 5 failure-aware server selection; `mark_failure`, `mark_success`, `available?`, and `get_next_server` with configurable TTL
* `RSIP::Resolver::TransportSelector` -- RFC 3263 Section 4.1 transport selection algorithm; `select_transport(uri, supported_transports)` returns `{ transport:, port:, servers: }` or `nil`
* `RSIP::Message::Framing` -- RFC 3261 Section 7.5 message framing utilities: `CRLF`, `HEADER_BODY_SEPARATOR` constants, `frame_headers`, `frame_body`, and `validate_framing`
* `SIPRequest` method predicates -- `invite?`, `ack?`, `bye?`, `cancel?`, `options?`, `register?`, `refer?`, `subscribe?`, `notify?`, `info?`, `prack?`, `update?` (RFC 3261 Section 8)
* `SIPRequest#invite_target` -- returns the Request-URI for INVITE messages, `nil` for all other methods (RFC 3261 Section 8.1.1.1)
* `SIPRequest#transaction_id` -- computes the RFC 3261 Section 17.2.3 transaction identifier from the top Via branch parameter and request method; INVITE, ACK, and CANCEL share the same transaction key
* `RSIP::Dialog` -- RFC 3261 Section 12 dialog state machine with `from_uac` / `from_uas` factory methods, `confirm!` / `terminate!` state transitions, `validate_in_dialog_request`, `route_request`, and `early?` / `confirmed?` / `terminated?` predicates
* `RSIP::Dialog` attributes: `local_cseq`, `remote_cseq`, `remote_target` tracking dialog CSeq state and remote contact URI

### Changed

* `RSIP::Dialog::DIALOG_STATES` renamed to `RSIP::Dialog::STATES`

## 0.2.9

### Changes

* improved Ruby 3.4 compatibility by replacing deprecated URI APIs (`URI.unescape`, `URI.encode`) with supported equivalents
* added `cgi` require and adjusted URI encoding/decoding paths in parser and SIP URI helpers
* updated gem requirements for improved compatibility (`rspec ~> 3.0`, loosened `activesupport` and `i18n` runtime constraints)

## 0.2.8

### Changes

* changed gem requirements for activesupport and i18n
* refactored internal `RSIP::Message.parse` into private helper methods (`_extract_heading`, `_collect_headers`, `_instantiate_message`) for maintainability; no public API or behavioral change

## 0.2.7

### Changes

* changed multi_json version reqs

## 0.2.6

### Changes

* fixed status_code bug

## 0.2.4

### Changes

* moved regexps into constants
* removed a ';' from the AOR regexp to handle URIs that aren't enclosed in '<>'

## 0.2.2

### Changes

* small performance updates
* hashie updated to 2.0.5
