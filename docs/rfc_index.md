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
| [8760](https://www.rfc-editor.org/rfc/rfc8760) | SIP Digest Access Authentication | **Partial** | `lib/rsip/auth/digest_challenge.rb`, `lib/rsip/auth/digest_response.rb` | SHA-256 and SHA-512-256 algorithms with SHA-512/256 truncation. No multi-challenge negotiation: `Registration::ResponseReader.challenge` takes one value per response, preferring the header the status defines (`WWW-Authenticate` for 401, `Proxy-Authenticate` for 407) and falling back to the other. |
| [7616](https://www.rfc-editor.org/rfc/rfc7616) | HTTP Digest Access Authentication | **Partial** | `lib/rsip/auth/` | MD5 and MD5-sess challenge and response helpers. Narrow, not a full stack. |
| [3550](https://www.rfc-editor.org/rfc/rfc3550) | RTP: A Transport Protocol for Real-Time Applications | **Partial** | `lib/rsip/rtp.rb` | Fixed-header packet parse and serialize, plus RTCP packet structures. No media pipeline, jitter buffer, or session management. |
| [3551](https://www.rfc-editor.org/rfc/rfc3551) | RTP Profile for Audio and Video Conferences (AVP) | **Partial** | `lib/rsip/rtp.rb` | Static payload type table (`RTP::PayloadType`), covering audio types 0-18 and video 26/31/32/34 from Table 5. SDP returns raw fmt integers and does not consult the table. |
| [4168](https://www.rfc-editor.org/rfc/rfc4168) | SCTP as a Transport for SIP | **Partial** | `lib/rsip/transport/sctp.rb` | `SOCK_SEQPACKET` transport with a connection pool. Not loaded by `require "rsip/agent"`; require the file directly. |
| [7118](https://www.rfc-editor.org/rfc/rfc7118) | WebSocket as a Transport for SIP | **Partial** | `lib/rsip/transport/websocket.rb` | Connection state and one SIP message per read/write through the async client. No complete browser UA or application negotiation policy. |
| [4733](https://www.rfc-editor.org/rfc/rfc4733) | RTP Payload for DTMF Digits and Telephony Signals | **Partial** | `lib/rsip/rtp/telephone_event.rb` | `RTP::TelephoneEvent` decodes and encodes the four-byte named-event payload: event code, E bit, volume, and duration, and ignores the reserved bit on receipt (Section 2.3). Event segmentation, the RTP-level M bit, and the SDP `telephone-event` negotiation stay with the caller. |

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
| [5009](https://www.rfc-editor.org/rfc/rfc5009) | P-Early-Media | **Partial** | `lib/rsip/message/early_media_helper.rb`, `PEarlyMediaHeader` | Comma-separated em-params (Section 9); direction parameters in order with unknown and non-direction parameters discarded, excess parameters discarded and the last one repeated across remaining media lines, and the no-direction case refused as an authorization request (Section 8); `gated` emitted last. Media gating itself is out of scope per Section 7. No short header form (Section 11.1). |
| [3608](https://www.rfc-editor.org/rfc/rfc3608) | Service Route Discovery | **Partial** | `lib/rsip/registration/client.rb`, `ServiceRouteHeader` | `Registration::Client#service_route` stores the Service-Route values in response order, replaces them from each later 200 class response, and clears them when that response carries none, when a re-registration is refused, and when the registration is removed (Section 6.1). The stored set is exported in `to_h` and restored by `from_h`. Emitting it as a preloaded Route on outgoing requests is left to the caller, which Section 6.1 makes a MAY. Values are stored verbatim, so the Section 5 requirement that they carry `;lr` is not validated here, and the "registration expires and the UA does not re-register" case has no code path because the refresh timer always re-registers. |
| [7044](https://www.rfc-editor.org/rfc/rfc7044) | History-Info | **Partial** | `lib/rsip/message/history_info_helper.rb` | `HistoryInfoHelper.entries` returns each hi-entry's target URI, validated hi-index, and rc/mp/np target parameters in header order, and ignores hi-extensions as Section 5 requires. Maintaining the index tree per hop and anonymizing entries stay with the forwarding entity. |
| [3327](https://www.rfc-editor.org/rfc/rfc3327) | Path Header Field Support | **Partial** | `lib/rsip/registrar.rb`, `PathHeader` | The registrar builds an ordered path vector from the Path header field values, stores it on the binding (`lookup` returns `:path`), and copies those values into the Path header of the 200 class response (Section 5.3). Using the stored vector as a preloaded Route at the home proxy, and the Supported/path handling Section 5.3 leaves to local policy, stay with the caller. |
| [5806](https://www.rfc-editor.org/rfc/rfc5806) | Diversion Indication in SIP | **Partial** | `lib/rsip/message/diversion_helper.rb` | `DiversionHelper.entries` returns each diversion's pre-diversion URI with reason, counter, limit, privacy, and screen in header order, and `add_diversion` appends one diversion carrying the URI Section 3.1 requires. diversion-extension parameters stay in the raw value, and forwarding an existing header unchanged (Section 3.1) stays with the caller. |
| [3329](https://www.rfc-editor.org/rfc/rfc3329) | Security Mechanism Agreement | **Partial** | `lib/rsip/message/security_agreement_helper.rb`, `SecurityMechanismHeader` | `SecurityAgreementHelper` reads mechanism lists with q values and parameters, emits the Security-Client header together with the `sec-agree` Require and Proxy-Require values (Section 2.3.1), selects the highest-q mechanism the client knows, checks a Security-Verify list against the server's list for order and parameter equality, strips `sec-agree` once verified, and builds both the Security-Server header a 494 response must carry and the Security-Verify header later requests mirror the server list with. Establishing the mechanism on the wire stays with the caller. |
| [3323](https://www.rfc-editor.org/rfc/rfc3323) | Privacy Mechanism for SIP | **Partial** | `lib/rsip/message/privacy_helper.rb`, `lib/rsip/message/privacy_service.rb` | `PrivacyHelper` reads and writes the `;`-separated priv-values (Section 4.2). `PrivacyService.apply` takes a message and returns a sanitized copy: it enforces `none`, fails the request on an unsupported level when `critical` is present, strips Via and Record-Route, adds the service Via, replaces Contact, and removes each performed level plus the whole header and the `privacy` option-tag once nothing but `critical` remains (Sections 5 and 5.1). The returned `"message"` is rebuilt, so callers send the sanitized object rather than a stale raw string. Restoring stripped values on later messages needs per-dialog state and stays with the caller. |
| [3903](https://www.rfc-editor.org/rfc/rfc3903) | SIP Event State Publication | **Partial** | `lib/rsip/publication.rb` | `Publication` is a pure state machine: an initial publish carries no SIP-If-Match and requires a body, a refresh carries SIP-If-Match and no body, a modify carries both, and a removal sets Expires to 0 with no body (Sections 4.2 to 4.5). A 2xx SIP-ETag replaces the stored tag, and a 412 discards the tag and recommends an initial publication (Sections 4.3 and 5). Building and sending the PUBLISH request, plus the optional 423 retry, stay with the caller. The Request-URI is not part of the machine, so the Section 4.1 rule that an update keep the same Request-URI and Event relies on the caller reusing both. |
| [8496](https://www.rfc-editor.org/rfc/rfc8496) | P-Charge-Info | **Partial** | `lib/rsip/message/charge_info_helper.rb`, `PChargeInfoHeader` | `PChargeInfoHeader` parses the charge identity URI and `ChargeInfoHelper` exposes it, gates delivery on the recipient role (`:end_user_ua` refused, gateway roles allowed, an unknown role allowed because Section 5.2.2 conditions removal on the role being known), gates insertion on the originator role per the Section 5.2.1 SHOULD NOT, and strips the header for an end-user UA. Billing procedures remain outside the repo. |
| [3325](https://www.rfc-editor.org/rfc/rfc3325) | Private Extensions for Asserted Identity | **Partial** | `lib/rsip/message/trusted_identity_helper.rb`, `PAssertedIdentityHeader` | `TrustedIdentityHelper` reads the asserted and preferred identities, applies the Section 9.1 value rules (one identity, or one sip/sips value plus one tel value), replaces asserted identities that arrived from an untrusted element with the authenticated identity or removes them (Section 5), withholds the value from a UA when the source is untrusted (Section 8), gates forwarding on the trust of the next hop together with the `id` and `none` privacy tokens (Section 7), and strips either header when forwarding requires it (Sections 6 and 7). Authentication that produces the asserted identity stays with the caller. |
| [4412](https://www.rfc-editor.org/rfc/rfc4412) | SIP Resource Priority | **Partial** | `lib/rsip/message/resource_priority_helper.rb`, `ResourcePriorityHeader` | `ResourcePriorityHelper` reads every r-value across comma lists and repeated header fields, enforces the Section 3.1 token-nodot grammar and the one-namespace-per-message rule, decides when Section 4.6.2 makes a 417 mandatory (option tag present and no shared namespace), and builds the Accept-Resource-Priority list. Admitting or rejecting a request for lack of resources stays with the caller, and values the actor does not understand are left untouched as Section 4.6.2 requires. |
| [2976](https://www.rfc-editor.org/rfc/rfc2976) | The SIP INFO Method | **Partial** | `lib/rsip/message/info_helper.rb`, `lib/rsip/message/info_handler.rb` | `InfoHelper.build_info` builds an in-dialog INFO with an optional body and Content-Type (Sections 2.3 and 2.4), and `InfoHandler.build_response` answers 481 for an unknown call leg, 200 for a bodyless request on an existing call, 415 for a body type the server does not understand, and 200 for one it does (Section 2.2). The 487-on-CANCEL SHOULD needs cancellation state the message layer does not hold. |
| [3840](https://www.rfc-editor.org/rfc/rfc3840) / [3841](https://www.rfc-editor.org/rfc/rfc3841) | Indicating User Agent Capabilities / Caller Preferences | **Partial** | `lib/rsip/message/caller_preferences.rb`, `AcceptContactHeader`, `RejectContactHeader` | `CallerPreferences` implements the Section 7.2.4 matching core: case-insensitive token comparison, case-sensitive angle-bracketed values, numeric comparison with the predicate operators, the Reject-Contact rule that discards a predicate whose tag the contact lacks, the require rule that drops a partially matching contact, and the 1/N score. Extracting the preferences from a request, implicit preferences, Request-Disposition processing, and the q-value sort need a location service and stay with the caller. |
| [3066](https://www.rfc-editor.org/rfc/rfc3066) | Tags for the Identification of Languages | **Partial** | `lib/rsip/message/content_language_helper.rb` | `ContentLanguageHelper` splits the Content-Language list across repeated headers and validates each tag with the RFC 3066 Section 2.1 grammar (primary subtag 1*8ALPHA, subtags 1*8(ALPHA / DIGIT)), reporting malformed tags rather than rejecting the message. RFC 3261 Section 25 states a narrower subtag rule (letters only) while its Section 20.13 defers to the RFC 3066 grammar, so the wider grammar is used and no tag RFC 3261 permits is rejected. |

---

## Identity and STIR/SHAKEN (P3)

| RFC | Title | Status | Source | Notes |
| --- | --- | --- | --- | --- |
| [8224](https://www.rfc-editor.org/rfc/rfc8224) | Authenticated Identity Management in SIP | **Substantial** | `lib/rsip/auth/identity/`, `lib/rsip/agent/identity/` | Identity header signing and verification, SIP claim matching, and optional HTTPS credential retrieval. Call disposition is application policy. |
| [8225](https://www.rfc-editor.org/rfc/rfc8225) | PASSporT: Personal Assertion Token | **Substantial** | `lib/rsip/auth/identity/passport.rb`, `canonicalizer.rb` | Canonical JSON, ES256 with JOSE R/S signatures, keyed verification, `orig`, `dest`, and `iat` checks. Decode alone does not authenticate. |
| [8588](https://www.rfc-editor.org/rfc/rfc8588) | PASSporT Extension for SHAKEN | **Substantial** | `lib/rsip/auth/identity/passport.rb` | `shaken` profile, attestation levels A/B/C, and `origid` validation. |
| [8226](https://www.rfc-editor.org/rfc/rfc8226) | Secure Telephone Identity Credentials: Certificates | **Partial** | `lib/rsip/auth/identity/certificate_validator.rb`, `lib/rsip/agent/identity/credential_fetcher.rb` | X.509 path and extension checks, TNAuthList matching, application SPC authorization, and OCSP/CRL retrieval. Trust anchors and policy are caller-supplied. |

### STIR/SHAKEN public testing references

Non-RFC material used as the testing and framework context for the Identity
implementation. The ATIS framework documents and testbed are member/paid
publications; the links below are the publicly accessible entry points.

- **ATIS-1000074.v003** (joint ATIS/SIP Forum standard, approved August 16,
  2022): SHAKEN framework. Defines STI-AS/STI-VS/STI-PA/STI-CR/STI-CA roles,
  A/B/C attestation levels, the `shaken` PASSporT extension claims, certificate
  extension checks (ATIS-1000080 Clauses 6.3.5.1 and 6.4.1), and 438
  "Invalid Identity Header" handling when extension claims are missing.
  Public copy: [SIP Forum TWG-10 download](https://sipforum.org/download/sip-forum-twg-10-signature-based-handling-of-asserted-information-using-tokens-shaken-pdf?wpdmdl=2813).
- **ATIS Robocalling Testbed** (hosted in the Neustar Trust Lab): multi-vendor
  STI-AS/STI-VS interoperability against the IPNNI Task Force STI test plan
  (IPNNI-2018-00055R000, member document). Public evidence is dated 2017-2023
  (vendor interop notes); current testbed status was not verified. Notes are public, for
  example [Ribbon's STI qualification note](https://publicdoc.rbbn.com/display/IOT/Ribbon+STI+qualification+on+ATIS+Testbed+%3A+Interoperability+Note),
  which shows SBC-to-PSX HTTPS-triggered signing and verification call flows.
- **SIPp** ([github.com/SIPp/sipp](https://github.com/SIPp/sipp)): open-source
  SIP test tool and traffic generator with native STIR/SHAKEN signing. The
  Sipfront-contributed `[identity x5u=... attest="B" origtn=... desttn=...
  keypath=...]` scenario keyword generates the `Identity` header (PASSporT over
  ES256) inside a `<send>`; numbers can be injected from CSV fields
  (`origtn_file`/`origtn_field`, `desttn_file`/`desttn_field`). Useful for
  wire-side negative testing of RSIP's verification paths: mismatched
  From/To numbers, stale `iat`, wrong attestation, missing extension claims.
  [Feature write-up](https://sipfront.com/blog/2021/04/stir-shaken-authorization).
- **libstirshaken** ([github.com/signalwire/libstirshaken](https://github.com/signalwire/libstirshaken)):
  SignalWire's C implementation of STI-SP/AS and STI-SP/VS (plus STI-CA/PA
  elements) against RFC 8224 and 8588 with RFC 5280 path validation. Usable as
  an independent second implementation (test oracle) when cross-checking RSIP's
  Identity signing and verification.

---

## Referenced Only

Cited for grammar, history, or test material. Some rows carry narrow implemented subsets, noted per row.

| RFC | Where | Why it is cited |
| --- | --- | --- |
| [3960](https://www.rfc-editor.org/rfc/rfc3960) | `AlertInfoHeader` | Informational gateway model for early media and ringback (Sections 3 and 4). Its only normative text is the Section 6 guidance to encrypt session descriptions and negotiate transport security, which a signaling library does not implement. |
| [5589](https://www.rfc-editor.org/rfc/rfc5589) | `lib/rsip/message/refer_helper.rb`, `lib/rsip/refer_subscription.rb` | Informational call flows for transfer, built on RFC 3515, 4488, and 3891, which are implemented. |
| [6337](https://www.rfc-editor.org/rfc/rfc6337) | `lib/rsip/sdp.rb` | Informational clarifications of RFC 3264 offer/answer, implemented in `SDP::OfferAnswer`. |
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
decodes percent escapes and preserves valid UTF-8. See [URI handling](api_reference.md#uri-handling).
- **RFC 3261 Section 7.1 (bare LF input).** A message whose line endings are bare LF is
normalized to CRLF before parsing (`_normalize_line_endings` in `lib/rsip/message.rb`); devices,
log pipelines, and copy-paste workflows strip CR. Messages that already contain CRLF are passed
through unchanged, so CRLF is preserved byte-for-byte.
- **RFC 2782 Section 2 (SRV weight).** `Message::Resolver` orders SRV records deterministically
by priority then descending weight (`lib/rsip/message/resolver.rb:264`) instead of the RFC's
weighted random selection, so resolution is reproducible in tests and carrier diagnostics.
`Resolver::SrvResolver` performs the weighted pick, so callers that need RFC behaviour use it.

## Known Bugs

Gaps where the code does not do what the RFC says, as opposed to the deliberate deviations above.

None currently.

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
