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
| **RFC 3263** | **Partial** | `lib/rsip/message/resolver.rb`, `lib/rsip/resolver/`, `lib/rsip/resolver/transport_selector.rb`, `docs/transport.md` | The resolver implements NAPTR, SRV, and A/AAAA based SIP target selection. The transport manager itself only uses a size heuristic for UDP vs TCP, and the docs point callers to the resolver for fuller behavior, so support is not complete end to end. |
| **RFC 2782** | **Partial** | `lib/rsip/resolver/srv_resolver.rb`, `spec/lib/rsip/resolver/srv_resolver_spec.rb` | SRV priority and weight ordering are implemented in resolver scope. This is useful and tested, but it is not presented as a complete standalone RFC implementation outside SIP resolution. |
| **RFC 2915** | **Partial** | `lib/rsip/message/resolver.rb`, `lib/rsip/message/resolver/backend.rb`, `lib/rsip/message/resolver/backends/` | NAPTR records are parsed only to the extent needed for SIP transport selection. The repo does not implement the full RFC 2915 feature set. |
| **RFC 1035** | **Partial** | `lib/rsip/message/resolver/backends/dnsresolver_backend.rb`, `lib/rsip/message/resolver/backends/resolv_backend.rb` | The code uses A-record lookups as DNS plumbing for SIP resolution. That is not a full DNS implementation. |
| **RFC 3596** | **Partial** | `lib/rsip/message/resolver.rb`, `lib/rsip/message/resolver/backends/` | AAAA lookup support exists for IPv6 candidate resolution. The repo does not attempt to implement the RFC beyond that narrow use. |
| **RFC 3428** | **Partial** | `lib/rsip/message/message_helper.rb`, `lib/rsip/message/sip_request.rb`, `spec/lib/rsip/message/message_helper_spec.rb` | MESSAGE request construction is implemented, including the default `text/plain` content type behavior. The repo does not implement the full MESSAGE extension semantics beyond request building and body defaults. |
| **RFC 3581** | **Partial** | `lib/rsip/transport/manager.rb`, `docs/transport.md` | The transport manager adds `received` and `rport` to the top Via on inbound requests. That is useful RFC 3581 behavior, but it is only one slice of symmetric response routing support. |
| **RFC 5626** | **Partial** | `lib/rsip/outbound/flow.rb`, `lib/rsip/outbound/keep_alive.rb`, `lib/rsip/registration/client.rb`, `spec/agent/outbound/` | The agent tier has outbound flow tokens, `+sip.instance` and `reg-id` contact params, outbound negotiation, and CRLF keep-alives. That is meaningful support, but not enough to call the full RFC fully implemented. |
| **RFC 7118** | **Partial** | `lib/rsip/transport/websocket.rb`, `docs/transport.md`, `spec/lib/rsip/transport/websocket_spec.rb` | The WebSocket transport sends and receives one SIP message per frame. There is no evidence of complete SIP-over-WebSocket protocol coverage beyond the wrapper transport behavior. |

## URI, Body, Authentication, and Grammar RFCs

| RFC | Status | Primary evidence | Review |
|------|------|------|------|
| **RFC 3966** | **Partial** | `lib/rsip/message/parser.rb`, `lib/rsip/message/sip_uri.rb`, `lib/rsip/grammar/sip_grammar.rb` | The parser and URI model accept `tel:` URIs and related syntax. The implementation is practical and tolerant, but it is not a full tel URI RFC implementation. |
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
| **RFC 3265** | **Partial** | `lib/rsip/message/headers/header.rb`, `lib/rsip/grammar/sip_grammar.rb`, `README.md` | `Allow-Events` is parsed and SUBSCRIBE/NOTIFY are recognized as methods. There is no full event package implementation. |
| **RFC 4028** | **Partial** | `lib/rsip/message/headers/header.rb` (SessionExpiresHeader, MinSEHeader), `lib/rsip/message/session_timer_helper.rb`, `spec/lib/rsip/message/session_timer_helper_spec.rb` | `Session-Expires` and `Min-SE` headers are parsed as typed headers. `SessionTimerHelper` provides `session_timer_headers`, `session_timer_params`, `refresh_required?`, and `refresher?` helpers. No full session timer refresh state machine is integrated into transactions or dialogs. |
| **RFC 3515** | **Partial** | `lib/rsip/message/headers/header.rb` (ReferToHeader), `lib/rsip/message/refer_helper.rb`, `lib/rsip/grammar/sip_grammar.rb`, `spec/lib/rsip/message/refer_helper_spec.rb` | `Refer-To` header is parsed and REFER method is recognized. `ReferHelper` provides `build_refer`, `refer_target`, and `refer_request?` helpers. The full REFER transfer protocol (NOTIFY subscription, subscription state, error handling) is not implemented. |
| **RFC 3325** | **Partial** | `lib/rsip/message/headers/header.rb` | `P-Asserted-Identity` and `P-Preferred-Identity` headers are parsed. Trusted network identity semantics are not implemented end to end. |
| **RFC 8496** | **Partial** | `lib/rsip/message/headers/header.rb` | `P-Charge-Info` is parsed as a typed header only. The billing and network procedures behind the RFC are outside the repo. |
| **RFC 3262** | **Partial** | `lib/rsip/message/headers/header.rb` (RSeqHeader, RAckHeader), `lib/rsip/message/prack_helper.rb`, `spec/lib/rsip/message/prack_helper_spec.rb` | PRACK is now a recognized method. RSeq and RAck headers are parsed as typed headers. `PrackHelper` provides `reliable_provisional?` and `build_prack` helpers. Full reliable provisional state machine integrated into transaction FSMs is not implemented. |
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
  helpers, RFC 2782 SRV ordering, and RFC 5626 outbound helper behavior.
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
