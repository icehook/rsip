# RSIP RFC Index

Reference index for all RFCs relevant to this library. Each entry shows implementation
status, priority tier, and the primary source files that implement the specified behavior.

RFC text files are stored in `docs/rfc/` when available. Fetch them with:

```shell
curl -o docs/rfc/rfcNNNN.txt https://www.rfc-editor.org/rfc/rfcNNNN.txt
```

---

## Priority Tiers

| Tier | Meaning |
|------|---------|
| **P1 -- Core** | Base protocol. Must be correct for the library to function at all. |
| **P2 -- Interop** | Required for real-world carrier and PBX interoperability. |
| **P3 -- Identity** | STIR/SHAKEN signing and verification. FCC-mandated for US carriers. |

---

## Core (P1)

| RFC | Title | Status | Source Files | Notes |
|-----|-------|--------|--------------|-------|
| [3261](https://www.rfc-editor.org/rfc/rfc3261) | SIP: Session Initiation Protocol | **Partial** | `lib/rsip/message.rb`, `lib/rsip/dialog.rb`, `lib/rsip/transaction/`, `lib/rsip/proxy/`, `lib/rsip/registrar.rb`, `lib/rsip/auth/` | Base protocol. Transactions, dialogs, methods, routing, auth framework. Text in `docs/rfc/rfc3261.txt`. |
| [6026](https://www.rfc-editor.org/rfc/rfc6026) | Correct Transaction Handling for 2xx Responses to INVITE | **Implemented** | `lib/rsip/transaction/invite_client.rb`, `lib/rsip/transaction/invite_server.rb` | Fixes the INVITE server/client state machine in 3261. `:accepted` state, Timer M. |
| [3263](https://www.rfc-editor.org/rfc/rfc3263) | Locating SIP Servers | **Implemented** | `lib/rsip/resolver.rb`, `lib/rsip/resolver/srv_resolver.rb`, `lib/rsip/resolver/transport_selector.rb`, `lib/rsip/resolver/failover_cache.rb` | NAPTR/SRV/A resolution and transport selection. Text in `docs/rfc/rfc3263.txt`. |
| [3264](https://www.rfc-editor.org/rfc/rfc3264) | An Offer/Answer Model with SDP | **Partial** | `lib/rsip/sdp.rb` | Offer/answer model; media direction semantics. SDP parsed but offer/answer state machine not enforced. |
| [8866](https://www.rfc-editor.org/rfc/rfc8866) | SDP: Session Description Protocol | **Partial** | `lib/rsip/sdp.rb` | Obsoletes RFC 4566. Media line and codec extraction implemented. Full attribute parsing not implemented. |
| [3581](https://www.rfc-editor.org/rfc/rfc3581) | Symmetric Response Routing (rport) | **Partial** | `lib/rsip/proxy/via_helper.rb` | `rport` parameter referenced in Via handling. Full rport echo behavior not explicitly enforced. |
| [5626](https://www.rfc-editor.org/rfc/rfc5626) | Managing Client-Initiated Connections (Outbound) | **Not implemented** | -- | Persistent connection reuse, flow tokens, keepalives, multiple registration flows. |
| [5627](https://www.rfc-editor.org/rfc/rfc5627) | Obtaining and Using Globally Routable User Agent URIs (GRUU) | **Not implemented** | -- | pub-gruu and temp-gruu Contact parameters. |
| [8760](https://www.rfc-editor.org/rfc/rfc8760) | SIP Digest Access Authentication Scheme | **Implemented** | `lib/rsip/auth/digest_challenge.rb`, `lib/rsip/auth/digest_response.rb` | SHA-256 and SHA-512-256 algorithms, multi-challenge negotiation. Obsoletes RFC 7616 behavior. |
| [3550](https://www.rfc-editor.org/rfc/rfc3550) | RTP: A Transport Protocol for Real-Time Applications | **Not implemented** | -- | Media transport, sequencing, timestamps, RTCP. Out of scope for SIP signaling library. |
| [3551](https://www.rfc-editor.org/rfc/rfc3551) | RTP Profile for Audio and Video Conferences (AVP) | **Partial** | `lib/rsip/sdp.rb` | Static payload types referenced in SDP codec parsing. RTP framing out of scope. |
| [4733](https://www.rfc-editor.org/rfc/rfc4733) | RTP Payload for DTMF Digits and Telephony Signals | **Not implemented** | -- | Out-of-band DTMF (telephone-event). Payload type 101 recognized in SDP but not encoded/decoded. |
| [4734](https://www.rfc-editor.org/rfc/rfc4734) | Definition of Events for Modem, Fax, and Text Telephony Signals | **Not implemented** | -- | Companion to RFC 4733. Fax and modem passthrough events. Out of scope. |

---

## Required for Real Interop (P2)

| RFC | Title | Status | Source Files | Notes |
|-----|-------|--------|--------------|-------|
| [3262](https://www.rfc-editor.org/rfc/rfc3262) | Reliability of Provisional Responses (PRACK, 100rel) | **Partial** | `lib/rsip/transaction/invite_server.rb` | `PRACK` method recognized. `100rel` / `RSeq` / `RAck` headers not parsed. PRACK transaction not implemented. |
| [3311](https://www.rfc-editor.org/rfc/rfc3311) | The SIP UPDATE Method | **Partial** | `lib/rsip/message/sip_request.rb` | `UPDATE` recognized as a method predicate. No UPDATE-specific dialog or offer/answer handling. |
| [4028](https://www.rfc-editor.org/rfc/rfc4028) | Session Timers in the Session Initiation Protocol (SIP) | **Partial** | `lib/rsip/message/headers/` | `Session-Expires` and `Min-SE` parsed as generic headers. Refresher election logic not implemented. |
| [3325](https://www.rfc-editor.org/rfc/rfc3325) | Private Extensions to SIP for Network-Asserted Caller Identity | **Partial** | `lib/rsip/message/headers/` | `P-Asserted-Identity` parsed as generic header. Trust domain enforcement not implemented. |
| [3323](https://www.rfc-editor.org/rfc/rfc3323) | A Privacy Mechanism for the Session Initiation Protocol | **Not implemented** | -- | `Privacy` header not parsed. `id`/`header`/`session` tokens not enforced. |
| [3326](https://www.rfc-editor.org/rfc/rfc3326) | The Reason Header Field for the Session Initiation Protocol | **Not implemented** | -- | `Reason` header with protocol/cause/text not parsed. |
| [3966](https://www.rfc-editor.org/rfc/rfc3966) | The tel URI for Telephone Numbers | **Partial** | `lib/rsip/message/sip_uri.rb`, `lib/rsip/message/parser.rb` | `tel:` URIs parsed. `phone-context` and `isub` parameters not fully handled. |
| [7044](https://www.rfc-editor.org/rfc/rfc7044) | An Extension to the Session Initiation Protocol (SIP) for Request History Information | **Not implemented** | -- | `History-Info` header not parsed. Obsoletes RFC 4244. |
| [5806](https://www.rfc-editor.org/rfc/rfc5806) | Diversion Indication in SIP | **Not implemented** | -- | Historic status. `Diversion` header not parsed. Widely deployed on PBXs and carrier trunks. |
| [6665](https://www.rfc-editor.org/rfc/rfc6665) | SIP-Specific Event Notification | **Not implemented** | -- | `SUBSCRIBE`/`NOTIFY` framework. Obsoletes RFC 3265. Event headers not parsed. |
| [3903](https://www.rfc-editor.org/rfc/rfc3903) | Session Initiation Protocol (SIP) Extension for Event State Publication | **Partial** | `lib/rsip/message/` | `PUBLISH` method recognized. `SIP-ETag`/`SIP-If-Match` headers not parsed. |
| [3515](https://www.rfc-editor.org/rfc/rfc3515) | The Session Initiation Protocol (SIP) Refer Method | **Partial** | `lib/rsip/message/sip_request.rb` | `REFER` method recognized and `Refer-To` referenced. Implicit NOTIFY subscription behavior not implemented. |
| [4488](https://www.rfc-editor.org/rfc/rfc4488) | Suppression of Session Initiation Protocol (SIP) REFER Method Implicit Subscription | **Not implemented** | -- | `Refer-Sub: false` suppression not implemented. |
| [3891](https://www.rfc-editor.org/rfc/rfc3891) | The Session Initiation Protocol (SIP) Replaces Header | **Not implemented** | -- | `Replaces` header not parsed. Needed for attended transfer and call pickup. |
| [5589](https://www.rfc-editor.org/rfc/rfc5589) | Session Initiation Protocol (SIP) Call Control -- Transfer | **Not implemented** | -- | Informational. Call flows for transfer using RFC 3515, 4488, and 3891. |
| [3960](https://www.rfc-editor.org/rfc/rfc3960) | Early Media and Ringing Tone Generation in the Session Initiation Protocol | **Not implemented** | -- | Local vs. network ringback. Early media stream selection. |
| [5009](https://www.rfc-editor.org/rfc/rfc5009) | Private Header (P-Header) Extension to the Session Initiation Protocol (SIP) for Authorization of Early Media | **Not implemented** | -- | `P-Early-Media` header not parsed. |
| [6337](https://www.rfc-editor.org/rfc/rfc6337) | Session Initiation Protocol (SIP) Usage of the Offer/Answer Model | **Not implemented** | -- | Informational. Resolves RFC 3264 ambiguities. No implementation needed beyond correct offer/answer sequencing. |

---

## Identity / STIR/SHAKEN (P3)

| RFC | Title | Status | Source Files | Notes |
|-----|-------|--------|--------------|-------|
| [8224](https://www.rfc-editor.org/rfc/rfc8224) | Authenticated Identity Management in the Session Initiation Protocol | **Implemented** | `lib/rsip/auth/shaken_stir.rb` | `Identity` header generation and verification. Obsoletes RFC 4474. |
| [8225](https://www.rfc-editor.org/rfc/rfc8225) | PASSporT: Personal Assertion Token | **Implemented** | `lib/rsip/auth/shaken_stir.rb` | JWT token with `orig`, `dest`, `iat`, and attestation claims. |
| [8226](https://www.rfc-editor.org/rfc/rfc8226) | Secure Telephone Identity Credentials: Certificates | **Partial** | `lib/rsip/auth/shaken_stir.rb` | Certificate URL in `info` parameter carried. X.509 TNAuthList validation not implemented. |
| [8588](https://www.rfc-editor.org/rfc/rfc8588) | Personal Assertion Token (PASSporT) Extension for Signature-based Handling of Asserted information using toKENs (SHAKEN) | **Implemented** | `lib/rsip/auth/shaken_stir.rb` | `shaken` PASSporT type. Attestation levels A/B/C and `origid`. |

---

## Implementation Gap Summary

The table below lists RFCs that are **not implemented** or only **partially implemented**,
ordered by interoperability impact. These represent the backlog for bringing RSIP to full
carrier-grade compliance.

| Priority | RFC | Gap |
|----------|-----|-----|
| P1 | 5626 | Outbound connection reuse and flow tokens |
| P1 | 5627 | GRUU (pub-gruu, temp-gruu) |
| P2 | 3262 | PRACK / 100rel transaction and `RSeq`/`RAck` header parsing |
| P2 | 3326 | `Reason` header parsing (Q.850 cause codes on BYE/CANCEL) |
| P2 | 3323 | `Privacy` header parsing and enforcement |
| P2 | 6665 | SUBSCRIBE/NOTIFY framework |
| P2 | 3891 | `Replaces` header (attended transfer, call pickup) |
| P2 | 7044 | `History-Info` header |
| P2 | 5806 | `Diversion` header |
| P2 | 4488 | `Refer-Sub: false` suppression |
| P2 | 4028 | Session timer refresher election logic |
| P2 | 5589 | Transfer call flows (informational) |
| P2 | 3960 | Early media ringback handling |
| P2 | 5009 | `P-Early-Media` header |
| P3 | 8226 | X.509 TNAuthList certificate validation |

---

## RFC Text Files

The following files are stored locally in `docs/rfc/` for offline reference and for use in
cross-checking implementation correctness:

| File | RFC |
|------|-----|
| `docs/rfc/rfc3261.txt` | RFC 3261 -- SIP base protocol |
| `docs/rfc/rfc3263.txt` | RFC 3263 -- Locating SIP Servers |

All other RFC texts can be fetched from the canonical source:

```shell
curl -o docs/rfc/rfcNNNN.txt https://www.rfc-editor.org/rfc/rfcNNNN.txt
```

The `docs/rfc/` directory is excluded from linting. RFC text files must not be edited.
