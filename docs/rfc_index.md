# RSIP RFC Index

Every RFC that RSIP implements, cites, or deliberately leaves alone, with the source files that
carry the behavior. This is the single record of RFC coverage: when a status here and the code
disagree, the code is right and this file is the bug.

Full RFC 3261 compliance is a non-goal. Where the RFC and real-world carrier traffic disagree,
real-world traffic wins.

---

## Status Meanings

| Status | Meaning |
| --- | --- |
| **Substantial** | Large parts of the RFC are implemented and tested. Still not an end-to-end implementation. |
| **Partial** | Selected sections, headers, or helpers only. Usually a typed header, a method token, or one focused helper. |
| **Referenced** | Cited for grammar, historical context, a fixture set, or a dependency. Nothing is implemented. |
| **Not implemented** | No code. Listed so the gap is visible rather than assumed. |

No RFC in this repository is implemented end to end.

## Priority Tiers

| Tier | Meaning |
| --- | --- |
| **P1 Core** | Base protocol. Must be correct for the library to function at all. |
| **P2 Interop** | Required for real-world carrier and PBX interoperability. |
| **P3 Identity** | STIR/SHAKEN signing, verification, and certificate handling. |

---

## Core (P1)

| RFC | Title | Status | Source | Notes |
| --- | --- | --- | --- | --- |
| [3261](https://www.rfc-editor.org/rfc/rfc3261) | SIP: Session Initiation Protocol | **Substantial** | `lib/rsip/message/`, `lib/rsip/dialog.rb`, `lib/rsip/transaction/`, `lib/rsip/proxy/`, `lib/rsip/registrar.rb`, `lib/rsip/auth/` | The deepest implementation in the repo: parsing, framing, headers, dialogs, transactions, proxy helpers, registrar, response codes. |
| [6026](https://www.rfc-editor.org/rfc/rfc6026) | Correct Transaction Handling for 2xx Responses to INVITE | **Substantial** | `lib/rsip/transaction/invite_client.rb`, `lib/rsip/transaction/invite_server.rb` | Corrects the RFC 3261 INVITE FSMs. `:accepted` state and Timer M. |
| [3263](https://www.rfc-editor.org/rfc/rfc3263) | Locating SIP Servers | **Substantial** | `lib/rsip/message/resolver.rb`, `lib/rsip/resolver/` | NAPTR, SRV, and A/AAAA resolution; transport selection; Section 5 failover via `FailoverCache`. |
| [2782](https://www.rfc-editor.org/rfc/rfc2782) | A DNS RR for specifying the location of services (SRV) | **Partial** | `lib/rsip/resolver/srv_resolver.rb` | Priority and weight ordering with weighted random pick, scoped to SIP resolution. `Message::Resolver` instead sorts deterministically (see Known Deviations). |
| [2915](https://www.rfc-editor.org/rfc/rfc2915) | The Naming Authority Pointer (NAPTR) DNS RR | **Partial** | `lib/rsip/message/resolver/` | NAPTR parsed only as far as SIP transport selection needs. |
| [1035](https://www.rfc-editor.org/rfc/rfc1035) | Domain Names: Implementation and Specification | **Partial** | `lib/rsip/message/resolver/backends/` | A-record lookup as DNS plumbing. Not a DNS implementation. |
| [3596](https://www.rfc-editor.org/rfc/rfc3596) | DNS Extensions to Support IP Version 6 | **Partial** | `lib/rsip/message/resolver/` | AAAA lookup for IPv6 candidates. |
| [8866](https://www.rfc-editor.org/rfc/rfc8866) | SDP: Session Description Protocol | **Partial** | `lib/rsip/sdp.rb` | Obsoletes RFC 4566. `m=`, `c=`, `a=` (session and media), `rtpmap` (RFC 8866 Section 6.6), direction with session fallback and media override, and port-0 stream rejection. No full attribute grammar. RFC 8866 itself defines no `a=fingerprint`; see RFC 8122 below. |
| [8122](https://www.rfc-editor.org/rfc/rfc8122) | Connection-Oriented Media Transport over TLS in SDP (fingerprint) | **Partial** | `lib/rsip/sdp.rb` | `SDP#fingerprints` parses `a=fingerprint:<hash-func> <hex octets>` at session and media level (Section 5), and `#fingerprint?` reports presence. No fingerprint computation or TLS handshake checking. |
| [3264](https://www.rfc-editor.org/rfc/rfc3264) | An Offer/Answer Model with SDP | **Partial** | `lib/rsip/sdp.rb` | `SDP::OfferAnswer.answer` generates a complete answer: codec intersection, port-0 rejection (Section 8.2), direction inversion (Section 6.1), `o=`/`c=`/`t=` lines. The offer/answer state machine is not enforced. |
| [3581](https://www.rfc-editor.org/rfc/rfc3581) | Symmetric Response Routing (rport) | **Substantial** | `lib/rsip/proxy/via_helper.rb` | `add_via(rport: true)`, `stamp_received_rport`, `response_target`. |
| [5626](https://www.rfc-editor.org/rfc/rfc5626) | Managing Client-Initiated Connections (Outbound) | **Substantial** | `lib/rsip/outbound/`, `lib/rsip/registration_set.rb`, `lib/rsip/registration/client.rb` | Flow tokens, CRLF keep-alive, reg-id allocation, multi-flow reachability, `Supported`/`Require: outbound` negotiation. Keep-alive ping is the Section 3.5.1 double-CRLF. The `ob` parameter is not added: RFC 5626 puts it on dialog-forming Contacts and on the Path value an edge proxy inserts, never on the REGISTER Contact (#57). |
| [5627](https://www.rfc-editor.org/rfc/rfc5627) | Globally Routable User Agent URIs (GRUU) | **Partial** | `lib/rsip/message/sip_uri.rb` | `gruu?`, `pub_gruu`, `temp_gruu`, `gruu_type`, and the `+sip.instance` Contact parameter. No registrar-side GRUU minting. |
| [8760](https://www.rfc-editor.org/rfc/rfc8760) | SIP Digest Access Authentication | **Partial** | `lib/rsip/auth/digest_challenge.rb`, `lib/rsip/auth/digest_response.rb` | SHA-256 and SHA-512-256 algorithms with SHA-512/256 truncation. No multi-challenge negotiation: `Registration::Client` picks the first `WWW-Authenticate`/`Proxy-Authenticate` header (`lib/rsip/registration/client.rb:226`). |
| [7616](https://www.rfc-editor.org/rfc/rfc7616) | HTTP Digest Access Authentication | **Partial** | `lib/rsip/auth/` | MD5 and MD5-sess challenge and response helpers. Narrow, not a full stack. |
| [3550](https://www.rfc-editor.org/rfc/rfc3550) | RTP: A Transport Protocol for Real-Time Applications | **Partial** | `lib/rsip/rtp.rb` | Fixed-header packet parse and serialize, plus RTCP packet structures. No media pipeline, jitter buffer, or session management. |
| [3551](https://www.rfc-editor.org/rfc/rfc3551) | RTP Profile for Audio and Video Conferences (AVP) | **Partial** | `lib/rsip/rtp.rb` | Static payload type table (`RTP::PayloadType`), covering audio types 0-18 and video 26/31/32/34 from Table 5. SDP returns raw fmt integers and does not consult the table. |
| [4168](https://www.rfc-editor.org/rfc/rfc4168) | SCTP as a Transport for SIP | **Partial** | `lib/rsip/transport/sctp.rb` | `SOCK_SEQPACKET` transport with a connection pool. Not loaded by `require "rsip/agent"`; require the file directly. |
| [7118](https://www.rfc-editor.org/rfc/rfc7118) | WebSocket as a Transport for SIP | **Partial** | `lib/rsip/transport/websocket.rb` | Connection state and one SIP message per read/write through the async client. No complete browser UA or application negotiation policy. |
| [4733](https://www.rfc-editor.org/rfc/rfc4733) | RTP Payload for DTMF Digits and Telephony Signals | **Not implemented** | | Payload type 101 is recognized in SDP but never encoded or decoded. |

---

## Interop (P2)

### Implemented and substantial

| RFC | Title | Status | Source | Notes |
| --- | --- | --- | --- | --- |
| [3262](https://www.rfc-editor.org/rfc/rfc3262) | Reliability of Provisional Responses (PRACK, 100rel) | **Substantial** | `lib/rsip/message/prack_helper.rb`, `lib/rsip/transaction/invite_server.rb` | `RSeq`/`RAck` typed headers, `build_prack`, reliable-provisional retransmission via Timer G/H in the InviteServer FSM. |
| [3311](https://www.rfc-editor.org/rfc/rfc3311) | The SIP UPDATE Method | **Substantial** | `lib/rsip/message/update_helper.rb` | `build_update` with SDP body support and an `update_request?` predicate. No UPDATE-specific offer/answer sequencing. |
| [3326](https://www.rfc-editor.org/rfc/rfc3326) | The Reason Header Field | **Substantial** | `lib/rsip/message/reason_helper.rb`, `ReasonHeader` | Q.850 and SIP cause extraction, quoted `text` parameter handling, `add_reason` builder. |
| [3428](https://www.rfc-editor.org/rfc/rfc3428) | The SIP MESSAGE Method | **Substantial** | `lib/rsip/message/message_helper.rb`, `lib/rsip/message/body.rb` | `build_message`, `SIPResponse#message?`, `Body#cpim?` and `Body#text_plain?`. |
| [3515](https://www.rfc-editor.org/rfc/rfc3515) | The SIP REFER Method | **Substantial** | `lib/rsip/message/refer_helper.rb`, `lib/rsip/refer_subscription.rb`, `ReferToHeader` | `build_refer`, `refer_target`, and the implicit `refer` subscription lifecycle with sipfrag NOTIFY bodies. |
| [3891](https://www.rfc-editor.org/rfc/rfc3891) | The SIP Replaces Header | **Substantial** | `lib/rsip/message/replaces_helper.rb`, `ReplacesHeader` | `replaces_params`, `build_replaces_value`, `add_replaces`, `early-only` flag. Attended transfer and call pickup. |
| [4028](https://www.rfc-editor.org/rfc/rfc4028) | Session Timers | **Substantial** | `lib/rsip/message/session_timer_helper.rb`, `lib/rsip/dialog.rb`, `SessionExpiresHeader`, `MinSEHeader` | Session-Expires and Min-SE negotiation with a 90 s floor, refresher election, refresh-due checks on `Dialog`. |
| [4488](https://www.rfc-editor.org/rfc/rfc4488) | Suppression of REFER Implicit Subscription | **Substantial** | `lib/rsip/message/refer_sub_helper.rb`, `ReferSubHeader` | `Refer-Sub: false` emission and detection. |
| [6665](https://www.rfc-editor.org/rfc/rfc6665) | SIP-Specific Event Notification | **Substantial** | `lib/rsip/message/subscribe_notify_helper.rb`, `lib/rsip/subscription.rb`, `EventHeader`, `SubscriptionStateHeader`, `AllowEventsHeader` | Obsoletes RFC 3265. SUBSCRIBE and NOTIFY builders plus a pure `:pending`/`:active`/`:terminated` subscription FSM. |
| [3966](https://www.rfc-editor.org/rfc/rfc3966) | The tel URI for Telephone Numbers | **Substantial** | `lib/rsip/message/tel_uri.rb` | `TelURI` with `phone_number`, `phone_context`, `isub`, `extension`, `global?`/`local?`, Section 6 equality, and optional phonelib validation. |
| [4904](https://www.rfc-editor.org/rfc/rfc4904) | Representing Trunk Groups in tel/sip URIs | **Partial** | `lib/rsip/message/tel_uri.rb` | `tctx` trunk-context accessor only. |

### Header-level support only

These RFCs have a typed header class in `lib/rsip/message/headers/header.rb`, registered in
`STANDARD_FORMAT`. The header parses; the procedures behind it do not run.

| RFC | Header | Notes |
| --- | --- | --- |
| [3323](https://www.rfc-editor.org/rfc/rfc3323) | `Privacy` | `PrivacyHelper` reads and writes `;`-separated priv-values per Section 4.2. No privacy service is applied; the tokens are surfaced, not acted on. |
| [3325](https://www.rfc-editor.org/rfc/rfc3325) | `P-Asserted-Identity`, `P-Preferred-Identity` | No trust-domain enforcement. |
| [3327](https://www.rfc-editor.org/rfc/rfc3327) | `Path` | Registrar-side Path handling not implemented. |
| [3329](https://www.rfc-editor.org/rfc/rfc3329) | `Security-Client`, `Security-Server`, `Security-Verify` | No security agreement negotiation. |
| [3608](https://www.rfc-editor.org/rfc/rfc3608) | `Service-Route` | Route set is parsed, not applied. |
| [3840](https://www.rfc-editor.org/rfc/rfc3840) / [3841](https://www.rfc-editor.org/rfc/rfc3841) | `Accept-Contact`, `Reject-Contact`, `Request-Disposition` | Feature tags reachable via `SIPURI#feature_tags` and `#feature_tag?`. No caller-preference matching. |
| [3903](https://www.rfc-editor.org/rfc/rfc3903) | `SIP-ETag`, `SIP-If-Match` | `PUBLISH` is a recognized method token. No event state publication. |
| [4412](https://www.rfc-editor.org/rfc/rfc4412) | `Resource-Priority` | Namespace and priority tokens parsed; no admission control. |
| [5806](https://www.rfc-editor.org/rfc/rfc5806) | `Diversion` | Historic status, still widely deployed on PBXs and carrier trunks. |
| [7044](https://www.rfc-editor.org/rfc/rfc7044) | `History-Info` | Obsoletes RFC 4244. No index or `rc`/`mp`/`np` semantics. |
| [8496](https://www.rfc-editor.org/rfc/rfc8496) | `P-Charge-Info` | Billing procedures are outside the repo. |
| [3066](https://www.rfc-editor.org/rfc/rfc3066) | `Content-Language` | Tags stored, not validated. |

### Not implemented

| RFC | Title | Gap |
| --- | --- | --- |
| [2976](https://www.rfc-editor.org/rfc/rfc2976) | The SIP INFO Method | `INFO` is a recognized method token. No INFO package semantics. |
| [3960](https://www.rfc-editor.org/rfc/rfc3960) | Early Media and Ringing Tone Generation | Local vs. network ringback; early media stream selection. |
| [5009](https://www.rfc-editor.org/rfc/rfc5009) | P-Early-Media | Header not parsed. |
| [5589](https://www.rfc-editor.org/rfc/rfc5589) | SIP Call Control: Transfer | Informational. Call flows built on RFC 3515, 4488, and 3891. |
| [6337](https://www.rfc-editor.org/rfc/rfc6337) | SIP Usage of the Offer/Answer Model | Informational. Resolves RFC 3264 ambiguities. |

---

## Identity and STIR/SHAKEN (P3)

| RFC | Title | Status | Source | Notes |
| --- | --- | --- | --- | --- |
| [8224](https://www.rfc-editor.org/rfc/rfc8224) | Authenticated Identity Management in SIP | **Substantial** | `lib/rsip/auth/identity/`, `lib/rsip/agent/identity/` | Identity header signing and verification, SIP claim matching, and optional HTTPS credential retrieval. Call disposition is application policy. |
| [8225](https://www.rfc-editor.org/rfc/rfc8225) | PASSporT: Personal Assertion Token | **Substantial** | `lib/rsip/auth/identity/passport.rb`, `canonicalizer.rb` | Canonical JSON, ES256 with JOSE R/S signatures, keyed verification, `orig`, `dest`, and `iat` checks. Decode alone does not authenticate. |
| [8588](https://www.rfc-editor.org/rfc/rfc8588) | PASSporT Extension for SHAKEN | **Substantial** | `lib/rsip/auth/identity/passport.rb` | `shaken` profile, attestation levels A/B/C, and `origid` validation. |
| [8226](https://www.rfc-editor.org/rfc/rfc8226) | Secure Telephone Identity Credentials: Certificates | **Partial** | `lib/rsip/auth/identity/certificate_validator.rb`, `lib/rsip/agent/identity/credential_fetcher.rb` | X.509 path and extension checks, TNAuthList matching, application SPC authorization, and OCSP/CRL retrieval. Trust anchors and policy are caller-supplied. |

---

## Referenced Only

Cited for grammar, history, or test material. Some rows carry narrow implemented subsets, noted per row.

| RFC | Where | Why it is cited |
| --- | --- | --- |
| [2234](https://www.rfc-editor.org/rfc/rfc2234) | `lib/rsip/grammar/` | ABNF notation for the SIP grammar rules. `Grammar` implements a rule registry and Regexp-backed combinators (`lib/rsip/grammar.rb`, `lib/rsip/grammar/sip_grammar.rb` with the RFC 3261 Section 25 rules), though `Message` validation hand-checks rather than calling the engine. |
| [2045](https://www.rfc-editor.org/rfc/rfc2045) / [2046](https://www.rfc-editor.org/rfc/rfc2046) | `lib/rsip/message/body.rb` | MIME content-type parsing and multipart body splitting, only as far as SIP bodies need. |
| [3862](https://www.rfc-editor.org/rfc/rfc3862) | `lib/rsip/message/body.rb` | CPIM content type constant and predicate for MESSAGE bodies. |
| [2396](https://www.rfc-editor.org/rfc/rfc2396) | `lib/rsip/message/parser.rb` | Generic URI syntax background. |
| [2327](https://www.rfc-editor.org/rfc/rfc2327) | `lib/rsip/sdp.rb` | Obsolete predecessor to RFC 4566 and 8866. |
| [4566](https://www.rfc-editor.org/rfc/rfc4566) | `lib/rsip/sdp.rb` | Obsoleted by RFC 8866; still the section numbering the code cites. |
| [4475](https://www.rfc-editor.org/rfc/rfc4475) | `spec/support/sipit/` | SIP torture test fixtures. Validation coverage, not an implementation. Coverage: oversized message with many Via headers -> RFC 4475 3.1.1.7; message with no Content-Length but body present -> RFC 3261 7.3; Content-Length exceeding actual body -> RFC 4475 3.1.2.2; header line with no colon -> RFC 3261 7.3; header with empty value -> RFC 3261 7.3; multiple header lines with the same key -> RFC 3261 7.3.1/20.42; unusual URI schemes in headers -> RFC 4475 3.3.4; very long header value -> RFC 4475 3.1.1.7; non-UTF-8 bytes in URI -> RFC 3261 7.2/19.1.2; tab-indented continuation lines -> RFC 3261 7.3.1 |
| [2543](https://www.rfc-editor.org/rfc/rfc2543) | `lib/rsip/dialog.rb` | Historical context for strict vs. loose routing. |
| [2617](https://www.rfc-editor.org/rfc/rfc2617) | | Obsoleted by RFC 7616. Present as a text file for cross-reference only. |

---

## Known Deviations

- **RFC 3323 Section 4.2 (`Privacy`).** Reads accept `,` as well as the RFC's `;` separator,
because senders emit it. This is safe rather than ambiguous: Privacy is not a comma-separated
list header, so RFC 3261 Section 7.3.1 does not permit folding several Privacy headers onto one
comma-separated line, and a comma is therefore always a sender error rather than a legal list.
Writes always emit `;`.
- **RFC 3261 strictness.** The default mode accepts unknown methods, statuses, and transports.
Low-level parser methods return `nil` for input they cannot recognize; `Message.parse` raises
`SIPError` when it cannot classify a message. Pass `:strict => true` for the implemented RFC
checks, not full RFC conformance.
- **RFC 3261 Section 19.1.2 (URI escaping).** Serialization preserves historical generic URI
escaping, including SIP delimiters, rather than applying a separate safe set per component.
URI/user string helpers encode by default; positional `false` returns raw output. Parsing
decodes percent escapes and preserves valid UTF-8. See [URI handling](../README.md#uri-handling).
- **RFC 3261 Section 7.1 (bare LF input).** A message whose line endings are bare LF is
normalized to CRLF before parsing (`_normalize_line_endings` in `lib/rsip/message.rb`); devices,
log pipelines, and copy-paste workflows strip CR. Messages that already contain CRLF are passed
through unchanged, so CRLF is preserved byte-for-byte.

## Known Bugs

Deviations above are deliberate. These are gaps where the code does not do what the RFC says.

- `SessionTimerHelper.refresher?` returns true for both roles when `refresher` is nil
(`lib/rsip/message/session_timer_helper.rb:133`), while RFC 4028 Section 7.2 makes the
`Session-Expires` sender responsible.
- `Message::Resolver` sorts SRV records deterministically by priority then descending weight
(`lib/rsip/message/resolver.rb:263`) instead of RFC 2782 Section 2 weighted selection.
`Resolver::SrvResolver` does perform the weighted pick, so the two resolution paths disagree.

---

## Local RFC Text

33 RFC text files live in `docs/rfc/` for offline cross-checking:

```text
1035 2045 2046 2234 2327 2396 2543 2617 2782 2915 2976 3066
3261 3262 3263 3265 3311 3325 3428 3515 3551 3581 3596 3903
3966 4028 4475 4566 5626 7118 7616 8496 8866
```

Fetch any other from the canonical source:

```shell
curl -o docs/rfc/rfcNNNN.txt https://www.rfc-editor.org/rfc/rfcNNNN.txt
```

`docs/rfc/` is excluded from linting. RFC text files must never be edited.

---

## See Also

- [architecture_blueprint.md](architecture_blueprint.md) for module hierarchy and layer rules
- [extensions.md](extensions.md) for the extension helpers listed above, with worked examples
- [transport.md](transport.md) for RFC 3261 Section 18, RFC 4168, and RFC 7118 transports
- [security.md](security.md) for the agent tier threat model
