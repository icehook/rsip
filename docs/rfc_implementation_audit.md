# RFC Implementation Audit

This reference lists every RFC currently claimed, cited, or implied by the RSIP codebase and
records whether the repository actually implements it.

## Audit Method

- Searched `/home/runner/work/rsip/rsip/README.md`, `/home/runner/work/rsip/rsip/docs/*.md`,
  `/home/runner/work/rsip/rsip/CLAUDE.md`, and `/home/runner/work/rsip/rsip/lib/**/*.rb` for
  RFC references.
- Reviewed the referenced implementation files and the closest matching specs.
- Classified each RFC using the statuses below.

## Status Meanings

| Status | Meaning |
|------|------|
| **Substantial, not full** | Large parts of the RFC are implemented, but the repo does not provide a complete end-to-end implementation. |
| **Partial** | Only selected sections, helpers, headers, or behaviors are implemented. |
| **Referenced only** | The RFC is cited for grammar, historical context, a fixture set, or a dependency, but the repo does not implement the RFC itself. |
| **Claim drift** | A doc claims support that does not match the current implementation as written. |

## Core Protocol, Transport, and Registration RFCs

| RFC | Status | Primary evidence | Review |
|------|------|------|------|
| **RFC 3261** | **Substantial, not full** | `README.md`, `lib/rsip/message.rb`, `lib/rsip/dialog.rb`, `lib/rsip/transaction/`, `lib/rsip/proxy/`, `lib/rsip/registrar.rb` | This is the deepest implementation in the repo: message parsing, framing, headers, dialogs, transactions, proxy helpers, registrar behavior, and response code handling. It is still not a full RFC 3261 implementation, and the repo explicitly says it does not aim for full compliance. |
| **RFC 3263** | **Substantial (updated)** | `lib/rsip/message/resolver.rb`, `lib/rsip/resolver/`, `lib/rsip/resolver/transport_selector.rb`, `docs/transport.md` | `TransportSelector#resolve_failover` integrates with `FailoverCache` for RFC 3263 Section 5 failover across transports. Fallback chain: UDP -> TCP -> TLS -> SCTP. 5 new tests. |
| **RFC 2782** | **Partial** | `lib/rsip/resolver/srv_resolver.rb`, `spec/lib/rsip/resolver/srv_resolver_spec.rb` | SRV priority and weight ordering are implemented in resolver scope. This is useful and tested, but it is not presented as a complete standalone RFC implementation outside SIP resolution. |
| **RFC 2915** | **Partial** | `lib/rsip/message/resolver.rb`, `lib/rsip/message/resolver/backend.rb`, `lib/rsip/message/resolver/backends/` | NAPTR records are parsed only to the extent needed for SIP transport selection. The repo does not implement the full RFC 2915 feature set. |
| **RFC 1035** | **Partial** | `lib/rsip/message/resolver/backends/dnsresolver_backend.rb`, `lib/rsip/message/resolver/backends/resolv_backend.rb` | The code uses A-record lookups as DNS plumbing for SIP resolution. That is not a full DNS implementation. |
| **RFC 3596** | **Partial** | `lib/rsip/message/resolver.rb`, `lib/rsip/message/resolver/backends/` | AAAA lookup support exists for IPv6 candidate resolution. The repo does not attempt to implement the RFC beyond that narrow use. |
| **RFC 3428** | **Partial (updated)** | `lib/rsip/message/message_helper.rb`, `lib/rsip/message/sip_request.rb`, `lib/rsip/message/sip_response.rb`, `lib/rsip/message/body.rb`, `spec/lib/rsip/message/` | `SIPResponse#cseq_method` and `SIPResponse#message?` predicates. `Body::CPIM_CONTENT_TYPE` constant. `Body#cpim?` and `Body#text_plain?` predicates. 6 new tests. |
| **RFC 3581** | **Substantial (updated)** | `lib/rsip/proxy/via_helper.rb`, `spec/lib/rsip/proxy/via_helper_spec.rb` | `add_via` with `rport: true` adds bare rport. `stamp_received_rport` fills in received/rport. `response_target` extracts routing target from top Via using received/rport priority. 4 new tests. |
| **RFC 5626** | **Substantial (updated)** | `lib/rsip/outbound/flow.rb`, `lib/rsip/outbound/keep_alive.rb`, `lib/rsip/registration/client.rb`, `lib/rsip/registration_set.rb`, `spec/agent/outbound/`, `spec/lib/rsip/registration_set_spec.rb` | New `RegistrationSet` class manages multiple flows per AOR with reg-id allocation, flow registration, failure marking, and reachability. 17 new tests. |
| **RFC 7118** | **Substantial (updated)** | `lib/rsip/transport/websocket.rb`, `docs/transport.md`, `spec/lib/rsip/transport/websocket_spec.rb` | WebSocket transport connection state machine (`:disconnected`/`:connecting`/`:open`/`:closed`/`:failed`). `connect` transitions through connecting -> open. `close` transitions to closed. `mark_failed` transitions to failed. `STATES` constant. 7 new tests. |

## URI, Body, Authentication, and Grammar RFCs

| RFC | Status | Primary evidence | Review |
|------|------|------|------|
| **RFC 3966** | **Substantial (updated)** | `lib/rsip/message/tel_uri.rb`, `lib/rsip/message/parser.rb`, `lib/rsip/message/sip_uri.rb`, `spec/lib/rsip/message/tel_uri_spec.rb` | New `TelURI` class (subclass of `SIPURI`) with RFC 3966-specific accessors: `phone_number`, `phone_context`, `isub`, `extension`, `tctx`, `global?`, `local?`. Optional phonelib integration for `valid?`, `to_e164`, `country`, `national_format`, `international_format`. RFC 3966 Section 6 equality. `Parser.parse_uri` returns `TelURI` for `tel:` scheme. 36 new tests. |
| **RFC 2396** | **Referenced only** | `lib/rsip/message/parser.rb`, `docs/architecture_blueprint.md` | The parser cites RFC 2396 as URI background. The repo does not implement RFC 2396 as a separate deliverable. |
| **RFC 7616** | **Partial** | `lib/rsip/auth/digest_challenge.rb`, `lib/rsip/auth/digest_response.rb`, `spec/lib/rsip/auth/` | Digest challenge and response helpers exist and are tested, including MD5 and MD5-sess style behavior. This is still a narrow helper implementation, not a complete RFC 7616 stack. |
| **RFC 2617** | **Fixed (Claim drift resolved)** | `docs/security.md` | The security doc previously cited RFC 2617. All three references have been updated to RFC 7616, which matches the actual code in `lib/rsip/auth/`. |
| **RFC 2045** | **Partial** | `lib/rsip/message/body.rb` | MIME type parsing exists for SIP body handling. Only the content-type pieces needed by RSIP are implemented. |
| **RFC 2046** | **Partial** | `lib/rsip/message/body.rb`, `spec/lib/rsip/message/body_spec.rb` | Multipart body splitting is implemented. The repo does not attempt to implement the full MIME multipart RFC. |
| **RFC 2234** | **Partial** | `lib/rsip/grammar.rb`, `lib/rsip/grammar/sip_grammar.rb`, `spec/lib/rsip/grammar/` | The grammar layer translates selected ABNF rules into Ruby constants and validators. It is a SIP-focused subset, not a general ABNF implementation. |
| **RFC 3066** | **Partial** | `lib/rsip/message/headers/header.rb` | `Content-Language` is recognized and stored, but the language tags are not deeply parsed or validated. |
| **RFC 4566** | **Partial** | `lib/rsip/sdp.rb`, `README.md`, `spec/lib/rsip/sdp_spec.rb` | The SDP parser intentionally handles only `m=` and `c=` lines for telecom use cases. The README explicitly says it does not aim for full SDP compliance. |
| **RFC 2327** | **Referenced only** | `lib/rsip/sdp.rb` | RFC 2327 is cited as the obsolete predecessor to RFC 4566. It is not implemented independently. |
| **RFC 3551** | **Partial** | `lib/rsip/sdp.rb` | Payload type numbers are interpreted when extracting codecs. That is a narrow dependency, not full RFC 3551 support. |
| **RFC 4475** | **Referenced only** | `docs/architecture_blueprint.md`, `spec/support/sipit/` | The repo uses SIP torture test fixtures derived from RFC 4475. That is validation coverage, not an implementation of RFC 4475 itself. |

## Extension and Header RFCs

| RFC | Status | Primary evidence | Review |
|------|------|------|------|
| **RFC 3265** | **Substantial (updated)** | `lib/rsip/message/headers/header.rb` (EventHeader, SubscriptionStateHeader, AllowEventsHeader), `lib/rsip/message/subscribe_notify_helper.rb`, `lib/rsip/subscription.rb`, `spec/lib/rsip/subscription_spec.rb` | New `Subscription` class provides pure event subscription state machine (`:pending`/`:active`/`:terminated`). `subscribe_request` handles refresh/termination. `notify_request` follows Subscription-State transitions. `expire` handles timeout. 35 new tests. |
| **RFC 4028** | **Substantial (updated)** | `lib/rsip/message/headers/header.rb` (SessionExpiresHeader, MinSEHeader), `lib/rsip/message/session_timer_helper.rb`, `lib/rsip/dialog.rb`, `spec/lib/rsip/dialog_spec.rb` | `Dialog` now stores `session_expires` and `refresher`. `negotiate_session_timer` extracts Session-Expires, applies Min-SE floor, enforces 90s minimum. `session_timer_refresh_interval` returns half. `refresh_due?` checks elapsed time. 12 new tests. |
| **RFC 3515** | **Substantial (updated)** | `lib/rsip/message/headers/header.rb` (ReferToHeader), `lib/rsip/message/refer_helper.rb`, `lib/rsip/refer_subscription.rb`, `spec/lib/rsip/refer_subscription_spec.rb` | New `ReferSubscription` class tracks implicit subscription lifecycle (`:active`/`:terminated`) created by REFER. `event_header`, `notify_data` (sipfrag body), `subscription_state_header`, `ReferSubscription.suppressed?` (RFC 4488). 17 new tests. |
| **RFC 3325** | **Partial** | `lib/rsip/message/headers/header.rb` | `P-Asserted-Identity` and `P-Preferred-Identity` headers are parsed. Trusted network identity semantics are not implemented end to end. |
| **RFC 8496** | **Partial** | `lib/rsip/message/headers/header.rb` | `P-Charge-Info` is parsed as a typed header only. The billing and network procedures behind the RFC are outside the repo. |
| **RFC 3262** | **Substantial (updated)** | `lib/rsip/transaction/invite_server.rb`, `spec/lib/rsip/transaction/invite_server_spec.rb` | RFC 3262 reliable provisional response retransmission integrated into the InviteServer FSM. `send_response` accepts `reliable: true` to start Timer G/H. `prack_received` cancels timers. Timer H fires `report_prack_timeout`. Final response 3xx-6xx cancels reliable retransmission. 18 new tests. |
| **RFC 3311** | **Partial** | `lib/rsip/grammar/sip_grammar.rb` | UPDATE is recognized as a standard method. No UPDATE-specific transaction or dialog behavior exists. |
| **RFC 3903** | **Partial** | `lib/rsip/grammar/sip_grammar.rb` | PUBLISH is recognized as a standard method only. Event state publication behavior is not implemented. |
| **RFC 2976** | **Partial** | `lib/rsip/grammar/sip_grammar.rb` | INFO is recognized as a standard method only. INFO package semantics are not implemented. |

## Historical or Compatibility References

| RFC | Status | Primary evidence | Review |
|------|------|------|------|
| **RFC 2543** | **Referenced only** | `lib/rsip/dialog.rb` | RFC 2543 appears only as historical context for strict vs loose routing. The repo does not implement RFC 2543. |

## Overall Findings

- No RFC in this repository is fully implemented end to end.
- The strongest coverage is for core RFC 3261 parsing and state machines, RFC 3263 resolver
  helpers with failover, RFC 3262 reliable provisional (InviteServer FSM), RFC 3265 event subscription
  state machine, RFC 3428 MESSAGE predicates, RFC 3515 REFER subscription lifecycle, RFC 3581 symmetric
  response routing, RFC 4028 session timer negotiation, RFC 5626 registration set, and RFC 7118 WebSocket
  connection state machine.
- Most non-core RFC references are narrower than the surrounding docs may imply. In practice,
  they are usually one of:
  - a typed header parser
  - a recognized SIP method token
  - a focused helper around one section of an RFC
  - a dependency cited for syntax, DNS plumbing, or test fixtures
- The clearest documentation mismatch is `docs/security.md`, which still refers to RFC 2617
  while the auth helpers are documented in code as RFC 7616-based helpers.

## See Also

- [README.md](../README.md)
- [architecture_blueprint.md](architecture_blueprint.md)
- [transport.md](transport.md)
- [security.md](security.md)
