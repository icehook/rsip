# Overview

## 0.4.0

### Added

* `RSIP::Message::Header` typed header coverage for additional RFC 3261 Section 20 fields: `Authentication-Info`, `Content-Disposition`, and `Content-Language`
* `RSIP::Message::SIPURI#==` and `RSIP::Message::SIPURI.equivalent?` -- RFC 3261 Section 19.1.4 URI comparison helpers covering scheme/host normalization, default port handling, and equality-sensitive URI parameters
* `RSIP::Message::CancelHelper` -- RFC 3261 Section 9 CANCEL request construction and matching helpers: `build_cancel` and `matches_invite?`
* `RSIP::Message::ByeHelper` -- RFC 3261 Section 15 BYE request construction from dialog state via `build_bye`
* `RSIP::Message::OptionsHandler` -- RFC 3261 Section 11 OPTIONS 200 OK capability response builder with `Allow`, `Accept`, `Accept-Encoding`, `Accept-Language`, `Supported`, and optional `Contact` support
* `RSIP::Registrar` -- in-memory RFC 3261 Section 10 registrar with REGISTER processing, wildcard contact removal, `Min-Expires` enforcement, and binding lookup
* `RSIP::Proxy::ResponseContext` -- RFC 3261 Section 16.7 stateful proxy response aggregation and best-final-response selection
* `RSIP::Proxy::TargetResolver` -- RFC 3261 Section 16.5 target-set resolution with `maddr` handling and injected location-service lookup
* `RSIP::Proxy::CancelGenerator` -- RFC 3261 Section 16.10 helper for generating branch-specific proxy CANCEL requests from forwarded requests still pending a final response

### Changed

* `RSIP::Dialog` now exposes `local_uri` and `remote_uri` alongside existing dialog state, making it easier to construct in-dialog requests such as BYE from established dialog context

## 0.3.1

### Added

* `RSIP::Auth::DigestChallenge` -- server-side Digest authentication challenge generation and nonce validation per RFC 3261 Section 22.2 / RFC 7616; `generate`, `build_header`, and `valid_nonce?` class methods
* `RSIP::Auth::DigestResponse` -- client-side Digest authentication credential computation per RFC 3261 Section 22.2 / RFC 7616; `compute` and `build_header` class methods supporting `qop=auth` and no-qop modes
* `RSIP::Proxy::StatelessForwarder` -- stateless proxy request-forwarding per RFC 3261 Section 16; `forward`, `add_record_route`, `add_path`, and `strip_route` class methods; all operations treat input as immutable and return new objects
* `RSIP::Proxy::ViaHelper` -- RFC 3261 Section 16 proxy Via header helpers; `add_via`, `remove_top_via`, `validate_top_via`, and `decrement_max_forwards` class methods
* `RSIP::Transaction::InviteClient` -- RFC 3261 Section 17.1.1 INVITE client transaction state machine; pure FSM returning `Result` structs with `:state` and `:actions` arrays on each transition
* `RSIP::Transaction::InviteServer` -- RFC 3261 Section 17.2.1 INVITE server transaction state machine; same pure FSM contract as client transactions
* `RSIP::Transaction::NonInviteClient` -- RFC 3261 Section 17.1.2 non-INVITE client transaction state machine
* `RSIP::Transaction::NonInviteServer` -- RFC 3261 Section 17.2.2 non-INVITE server transaction state machine
* `RSIP::Transaction::Layer` -- RFC 3261 Section 17 transaction registry; `create_client`, `create_server`, `match_client`, and `match_server` methods keyed by Via branch and CSeq method
* `RSIP::Transaction::Timers` -- RFC 3261 Appendix A timer constants (`T1`, `T2`, `T4`, and derived values) in milliseconds; timer instances returned from state-machine transitions for caller-managed scheduling
* Additional SIP headers added to `RSIP::Message::Header`: `Authentication-Info`, `Error-Info`, `Min-Expires`, `Proxy-Authenticate`, `Proxy-Authorization`, `Proxy-Require`, `Replaces`, `Require`, `Retry-After`, `Server`, `Supported`, `Timestamp`, `Unsupported`, `User-Agent`, `Warning`, `WWW-Authenticate`
* `RSIP::Message.parse` strict mode now validates `Content-Length` header presence and byte-exact body length match (RFC 3261 Section 18.3)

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
