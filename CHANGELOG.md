# Overview

## [Unreleased]

## [0.13.0] - 2027-01-01

### Added

* `RSIP::Message.from_h`, rebuilding a `SIPRequest` or `SIPResponse` from a `to_h` export with
  byte-identical wire serialization (#60)
* `to_h` exports now carry the raw header lines under `headers["_raw"]`, so headers rebuild
  with display names, header params, and compact forms intact (#60)
* `to_h` exports carry a `"version_key"` of 1 for forward format migration (#60)
* Binary bodies are base64-encoded in `to_h` with a `"body_encoding"` marker and decoded by
  `from_h`, so `JSON.dump(to_h)` works for messages with non-UTF-8 bodies (#62)
* `SIPResponse.serialize_sip`, mirroring the request framer so the response reconstruction path
  shares explicit Content-Length framing (#60)

### Changed

* `to_h` exports route the body through a shared `BodyExport` helper; UTF-8-safe bodies export
  plain with no marker, so existing exports are unchanged (#62)

### Fixed

* Body framing in `SIPResponse.build` now recalculates Content-Length from the actual body and
  replaces conflicting spellings, matching the request framer (#60)

## [0.12.0] - 2027-01-01

### Added

* `Message::Framing.declared_content_length` and `Framing.unfolded_fields`, one reader for the body
  length that a stream framer and a strict parse both use
* `Header.canonical_name`, mapping compact and long header names to one canonical name
* `SIPRequest#request_target` and `SIPURI#wire_uri`, so a parsed request keeps the spelling it
  arrived with
* `ReferSubscription#refer_cseq`, `ReferSubscription.from_h`, and `"refer_cseq"` in its snapshot
* `ResponseReader.bindings`, `ResponseReader.select_binding`, and `contact:`/`sip_instance:`/
  `reg_id:` selection on `contact_expires` and `expires_hint`
* `Registration::Client.from_h` takes `now:` to date a restored grant

### Changed

* **BREAKING:** The gem now requires Ruby >= 3.0 to install, matching the Core tier metadata and
  the versions CI exercises; the gemspec no longer advertises 2.7
* **BREAKING:** `ReferSubscription` correlates NOTIFYs by the REFER CSeq in `Event: refer;id=`
  instead of the Call-ID, and its NOTIFY bodies are CRLF-terminated SIP status lines
  (RFC 3515 Sections 2.4.5 and 2.4.6)
* **BREAKING:** `Transport::Manager` refuses to send `sips:` requests over a cleartext transport
  and requires a secure transport to be configured
* **BREAKING:** `Transaction::Layer` keys the registry by side and method (`client:`/`server:`),
  so a CANCEL gets its own transaction and no longer collides with the INVITE it cancels
* **BREAKING:** Registration snapshots use version 3, record the grant start, and collapse an
  in-flight state that cannot be resumed instead of restoring it inert
* **BREAKING:** `ResponseReader::ExpiresHint` reports `short` instead of `clamped`, and a short
  grant is scheduled from the granted value rather than raised to a 60 second floor
* **BREAKING:** `InfoHelper.build_info` raises `ArgumentError` when a body arrives without a media
  type, and `Header.parse_line`/`GenericHeader#serialize` refuse line breaks in a header value
* **BREAKING:** `SecurityAgreementHelper` treats a malformed `q` value as invalid rather than as
  the highest preference
* `SIPRequest` serialization emits exactly one `Content-Length` computed from the body bytes, and
  keeps the original escaped Request-URI through a lenient parse
* `RTP::Packet` keeps header extension data and padding through parse and serialize and rejects a
  CSRC list longer than the packet
* Registration recovery: a final refusal returns to a retryable state, an unregister carries its
  authorization and binding identity, and snapshots cannot restore an unmatched in-flight request
* REGISTER responses now select the binding for the client's own Contact, and a short grant is
  scheduled from the grant itself instead of being raised to a 60 second minimum
* The gem manifest is derived from the working tree, so `gem build` works without Git metadata

### Fixed

* Header privacy applied to compact `v` and `m` headers, Digest challenges offering several `qop`
  values, strict-routed BYE and PRACK, `P-Asserted-Identity` retention for `Privacy: none; id`,
  OPTIONS capability header types, and disabled SDP streams answered with port 0
* Malformed direct resolver candidates, stale or partially applied REGISTER updates, late
  non-INVITE Timer F timeouts, RTP extension payloads, and outbound flow state restored by the
  constructor
* Escaped delimiters in a URI stayed inside their component, a malformed percent escape returns nil
  in lenient mode and `SIPParserError` in strict mode, and a header block ends at its first empty
  line
* Stream framing reads the compact `l` spelling, counts bytes rather than characters, and refuses a
  frame whose repeated `Content-Length` values disagree
* Credential downloads are capped while streaming (certificate, CRL, and OCSP), and reserved IPv6
  addresses are treated like reserved IPv4 addresses
* TLS closes its underlying socket, UDP reopens after `close`, and the resolver defaults a direct
  target to the scheme's transport

## [0.11.1] - 2026-12-21

### Added

* Added the MIT license and included it in the gem package

## [0.11.0] - 2026-12-21

### Changed

* **BREAKING:** Registration client snapshots now use version 2 and omit the password and
  computed authorization. Restore password-bearing version 1 snapshots with an explicit
  `password:` from your credential store, then replace them with `to_h` output
* REGISTER actions with authorization include the wire header name, distinguishing
  `Authorization` from `Proxy-Authorization`
* `Message::PrivacyService.apply` reports supported levels it does not perform under a new
  `"deferred"` key, so `"applied"` and `"unsupported"` no longer leave such a level unaccounted for
* `Registration::ResponseReader.challenge` takes `status:` and prefers the header the status
  defines, instead of always reading `WWW-Authenticate` first
* Reorganized the README, added a dedicated API reference, and synchronized the Agent and architecture guides

### Fixed

* `Registration::Client.from_h` and `Publication.from_h` reject a payload whose state is missing
  or unknown instead of restoring a state the machine never enters
* Registration lifetime parsing uses only valid outer Contact expiry parameters or valid Expires fields, and clamp warnings report the original accepted lifetime
* Preserved the request URI when rebuilding a request to apply header privacy
* `Registration::ResponseReader.raw_headers` propagates exceptions from supported adapters
  rather than reporting them as missing headers. `Registration::DigestHandshake.authorization`
  handles unsupported algorithms without swallowing unrelated exception classes

### Infrastructure

* Limited the gem package to library code and release documents, and removed vendored gems from Git ([#59](https://github.com/icehook/rsip/pull/59))

## [0.10.0] - 2026-12-21

### Added

* RFC 2976 INFO request builder and UAS response policy (`Message::InfoHelper`, `Message::InfoHandler`)
* RFC 3066 Content-Language tag validation (`Message::ContentLanguageHelper`)
* RFC 3323 privacy service that applies the header privacy function (`Message::PrivacyService`)
* RFC 3325 asserted-identity helpers with trust-domain gates (`Message::TrustedIdentityHelper`)
* RFC 3327 Path vector storage and echo in the registrar (`Registrar`)
* RFC 3329 security mechanism agreement helpers (`Message::SecurityAgreementHelper`)
* RFC 3608 Service-Route storage on the registration client (`Registration::Client#service_route`)
* RFC 3840/3841 caller-preference matching (`Message::CallerPreferences`)
* RFC 3903 event state publication state machine (`Publication`)
* RFC 4412 resource-priority validation and 417 policy (`Message::ResourcePriorityHelper`)
* RFC 4733 named telephone-event payload codec (`RTP::TelephoneEvent`)
* RFC 5009 P-Early-Media parsing and direction mapping (`Message::EarlyMediaHelper`, `Message::Header::PEarlyMediaHeader`)
* RFC 5806 Diversion header reading and building (`Message::DiversionHelper`)
* RFC 7044 History-Info entry parsing (`Message::HistoryInfoHelper`)
* RFC 8122 certificate fingerprint parsing in SDP (`SDP#fingerprints`, `SDP#fingerprint?`)
* RFC 8496 P-Charge-Info helpers with role gates (`Message::ChargeInfoHelper`)

### Changed

* `Message::SessionTimerHelper.refresher?` returns nil instead of true for a UAS when Session-Expires carries no refresher parameter, so the choice stays open instead of naming the UAS
* `Message::PrivacyService.apply` takes a SIP message and returns `"message"`, a rebuilt sanitized copy, instead of mutating a header array; the input is never modified and the sanitized object is the one that serializes
* Vendored the RFC 8866 text locally and updated the local RFC count in the README and documentation index
* Added the `CONTEXT.md` domain glossary and the `CLAUDE.md` agent configuration
* Refreshed the architecture blueprint against the current code

### Fixed

* `Publication` returns to a retryable state after a refused PUBLISH and keeps the stored entity-tag when a refresh response omits SIP-ETag
* `RTP::TelephoneEvent` field writers enforce the payload ranges, so an out-of-range value can no longer spill into a neighbouring field
* `Message::PrivacyService` keeps the first Via when no replacement is supplied, and no longer lets a malformed `none` list bypass the critical check
* `Message::InfoHelper` rejects header values carrying a line break
* `Message::ResourcePriorityHelper` treats an absent header field as valid and checks Proxy-Require for the option tag
* `Message::CallerPreferences.reject_match?` discards a reject predicate whose tags the contact does not all carry
* `Message::DiversionHelper.add_diversion` refuses a counter or limit outside the 1*2DIGIT range
* Outbound keep-alive sends the RFC 5626 Section 3.5.1 double-CRLF ping, so a compliant peer answers with a pong (Fixes #56)

## [0.9.5] - 2026-10-25

### Changed

* Synchronized the README and documentation with Ruby 2.7 core support, optional agent dependencies, URI encoding, and the current identity APIs; improved navigation, cross-links, and formatting
* Reworked security and infrastructure explanations to distinguish implemented controls from application-owned transport, timer, persistence, and queue responsibilities
* Documented the checked-in benchmark workloads and labeled retained runtime comparisons as historical measurements

### Fixed

* Corrected documentation examples for registration options, refresh timers, subscription transitions, callback error fields, Digest challenges, and PASSporT signing; made no runtime behavior or dependency changes

## [0.9.4] - 2026-10-25

### Patch

* Version bump. No code changes since 0.9.3.

## [0.9.3] - 2026-10-25

### Fixed

* Restored historical percent-encoding defaults for `SIPUser#user_string`, `SIPUser#params_string`, `SIPURI#params_string`, and `SIPURI#headers_string` using `URI::DEFAULT_PARSER.escape`, retaining Ruby 2.7.0 compatibility and routengn-ruby Contact template output (`#` becomes `%23`, while SIP delimiters and routing numbers remain unchanged); documented positional `false` as the raw-output opt-out, such as `user_string(false)` and `params_string(false)`
* Replaced the character-based `SIPURI#uri_encode` escaper with byte-correct UTF-8 escaping and preserved valid decoded UTF-8 during URI parsing; covered parse/rebuild cycles and builder composition against double-escaping

## 0.9.2

### Added

* Ruby 2.7.0 support for the core tier (parsing, building, auth, proxy, transaction). `required_ruby_version` is lowered from `>= 3.0` to `>= 2.7`; the agent tier still requires Ruby >= 3.3 and keeps its `LoadError` guard. The full suite passes under Ruby 2.7.0p0 (2728 examples) and Ruby 4.0.9 (2824 examples, agent tier included).

### Changed

* `multi_json` is no longer a runtime dependency; PASSporT JSON parsing now uses the Ruby stdlib `json` library directly (`JSON.parse` in `Passport._parse_json_object`). This removes a dependency that is broken for any version usable on Ruby 2.7 when consumers also have `json >= 3.1` (the `json_gem` adapter passes `create_additions`/`quirks_mode` as keywords that `json >= 3.1` rejects), and eliminates adapter-selection fragility. Specs that inspected token segments were converted from `MultiJson.load/dump` to `JSON.parse/JSON.generate`.

### Fixed

* `RSIP::Auth::Identity::Passport` failed to load when required directly: it referenced `Canonicalizer`, `MultiJson`, and `VerificationResult` without requiring them (it only worked when another part of the application had loaded them first). It now requires `openssl`, `json`, `canonicalizer`, and `verification_result` itself.
* `spec/lib/rsip/transport/sctp_spec.rb`'s SCTP-availability test silently skipped its assertion on hosts where kernel SCTP is available (the test relied on a live `connect(2)` failing). It now stubs `Socket.new` to raise `SocketError` deterministically and asserts the descriptive "SCTP not supported on this system" message, restoring `Socket.new` afterwards. Production behavior is unchanged: `Errno::ECONNREFUSED` remains a real connection failure, not "SCTP unavailable".
* `spec/lib/rsip/transport/tls_spec.rb`'s fresh-require check shelled out to a bare `ruby`, which could resolve to a different interpreter than the one running the suite and capture unrelated warnings into the comparison. It now invokes `RbConfig.ruby` and discards stderr.

### Infrastructure

* Runtime dependencies verified by installing one 4.0-built `rsip-0.9.2.gem` into clean `GEM_HOME`s on both Ruby 2.7 and Ruby 4.0: both install (with 2.7-appropriate versions of `activesupport`, `i18n`, `hashie`, `phonelib`) and load — core tier on 2.7, core + agent tier on 4.0.

## 0.9.1

### Security

* `Passport.verify` is fail-closed and verifies the JWS signature before accepting any claims. A missing or unsupported key fails with `unsupported_key_type` before any claim evaluation; a token signed with the wrong key fails as `signature_failed` even when its claims are stale, so unauthenticated data never leaks claim validity.
* `VerificationService.verify` runs keyed PASSporT signature verification against the leaf certificate key before certificate-chain and SPC authorization validation. Caller-supplied authorization callbacks can no longer be invoked by forged tokens.
* TCP transport framing: when the receive buffer exceeds `MAX_BUFFER_SIZE` (1 MiB) without a complete frame, `receive_message` raises `RSIP::SIPError` so callers can close the socket, instead of silently discarding data; pipelined frames whose aggregate exceeds the cap still frame correctly one message at a time.
* `CredentialFetcher` DNS resolution no longer filters individual answers: a resolution containing any reserved/private address is rejected outright unless the host is explicitly allow-listed, closing the DNS-rebinding interleaving window. TLS connections now pass the DNS hostname for SNI and certificate hostname verification while connecting to the pinned IP (`ipaddr`), fixing a connection mode that skipped hostname verification entirely.
* `CredentialFetcher` response cache is bounded (`MAX_CACHE_ENTRIES`) with expired-entry pruning and soonest-expiring eviction; previously it grew without bound across distinct credential URLs.
* `RSIP::Agent::Configuration::IdentitySection#inspect` no longer exposes `allowed_private_hosts` (internal infrastructure names).
* `HeaderValue` rejects duplicate `info`/`alg`/`ppt` parameters in Identity header values.

### Changed

* TCP transport buffers are capped (`RSIP::Transport::TCP::MAX_BUFFER_SIZE`): a peer that never completes a Content-Length frame can no longer pin unbounded memory per connection; the buffer is reset when the cap is exceeded without a complete frame.

### Fixed

* `CredentialFetcher` certificate chains are ordered by issuer relationship (leaf first) instead of alphabetically by subject, which broke multi-intermediate validation order.
* `spec/spec_helper.rb` no longer does a top-level `include RSIP`, which leaked `RSIP::VERSION` into every module's ancestor chain and broke `IO::Buffer::VERSION` under Ruby 4 when the agent tier loaded `async`; core namespace constants are now aliased explicitly.

## 0.9.0

### Added

* STIR/SHAKEN identity framework (`RSIP::Auth::Identity`, core tier, network-free): `Passport` (PASSporT build/verify with ES256 JWS signatures per RFC 8225), `Canonicalizer` (canonical JSON serialization), `HeaderValue` (Identity header parse/build), `AuthenticationService` (SIP request signing), `VerificationService` (SIP request verification), `CertificateValidator` (X.509 chain, TNAuthList, and revocation per RFC 8226), `VerificationResult`, and `RevocationStatus`.
* Agent-tier identity services (`RSIP::Agent::Identity`, Ruby >= 3.3): `CredentialFetcher` for HTTPS certificate/CRL/OCSP retrieval with private-host allowlist, DNS-label validation, open/read timeouts, response size caps, cache TTL, and revocation policy; and an orchestrated `VerificationService` combining fetch and verify.
* `identity` configuration section in `RSIP::Agent::Configuration` (`allowed_private_hosts`, `open_timeout`, `read_timeout`, `max_bytes`, `cache_ttl`, `revocation_policy`) with validation and `identity:` mapping in hash/YAML loading.
* SIP response codes 428 (Use Identity Header), 436 (Bad Identity-Info), 437 (Unsupported Certificate), and 438 (Invalid Identity Header) in the response code table.

### Changed

* `RSIP::Auth::ShakenStir` class methods now delegate to the identity module and are marked deprecated; new code should use `RSIP::Auth::Identity::Passport` directly. `shaken_stir.rb` no longer requires `openssl`/`multi_json` itself and requires `rsip/auth/identity`, so a standalone `require "rsip/auth/shaken_stir"` still loads.

### Documentation

* README gained a STIR/SHAKEN identity section covering Passport signing/verification, request signing, certificate validation, `ShakenStir` compatibility, and agent-tier credential fetching; `docs/architecture_blueprint.md` updated for the identity modules.

## 0.8.0

### Changed

* Documentation overhaul: `README.md` fence-balance and `ruby -c` sweep over every fenced block, sections reordered, dead links removed, and Table of Contents aligned with section order. `docs/extensions.md` now covers the extended SIP helper family (PRACK, REFER, Refer-Sub, Replaces, UPDATE, SUBSCRIBE/NOTIFY, session timers, Reason, Privacy) plus `Subscription` and `ReferSubscription`. `rfc_implementation_audit.md` merged into `rfc_index.md` as the single RFC status record. `docs/plan/` (completed-phase scaffolding) deleted. `transport.md` corrected for TLS, SCTP, and `status_code`. `security.md` refreshed for RFC 8760 SHA-256 support and `Transport::TLS`. Non-ASCII punctuation removed per AGENTS.md. All 159 ruby blocks parse; link and anchor checks pass across every markdown file.
* Stale `.claude/skills/` agent configurations removed. The packaged agent scripts lived in `.agents/skills/` and the `.claude/skills/` tree was an orphan from an earlier plugin layout.

### Fixed

* `require "rsip/agent"` raised `LoadError: cannot load such file -- async/wrapper` and the whole agent tier was unreachable. The gemspec declared both `async >= 2.0` and `async-io >= 1.0`, which no longer co-resolve: `async-io` was folded into `async` 2.x and its 1.43 release still requires the `async/wrapper` file that `async` 2.x removed. The `async-io` dependency and its `require` are gone; nothing under `lib/` referenced `Async::IO`, and only `Transport::WebSocket` uses async at all. Every file in `spec/agent/` requires the `lib/rsip/agent/*.rb` files directly, so the suite never loaded the entry point and stayed green throughout; `spec/agent/entry_point_spec.rb` now loads it in a subprocess.
* `Privacy` header values are parsed on `;` per RFC 3323 Section 4.2 (`priv-value *(";" priv-value)`), not on `,`. `Privacy: id;header` previously yielded the single token `"id;header"`, so `PrivacyHelper.id_privacy?` returned false for a well-formed header and `private?` misreported `Privacy: none;id`. `PrivacyHelper.add_privacy` now emits `id;critical` rather than `id, critical`. Reads still accept `,` as a sender error: Privacy is not a comma-separated list header, so RFC 3261 Section 7.3.1 never folds several onto one line and a comma cannot be a legal list. Affects `PrivacyHelper.privacy_types`, `.private?`, `.id_privacy?`, `.add_privacy`, and `Header::PrivacyHeader#parsed_value`.

### Added

* RFC-enforcement test guards: `spec/support/sipit/fixture_manifest.yml` now classifies all 42 SIPit torture fixtures (`legal` / `strict` / `spot_checks`) with a completeness gate, every `strict`-bucket fixture has an explicit per-option strict-mode outcome assertion, and `docs/rfc_index.md`'s RFC 4475 row pins each `rfc4475_torture_spec.rb` case to its RFC section (cross-checked by spec). Duplicate `To`/`Call-ID` (RFC 4475 3.3.8) and unterminated-quote (3.1.2.6) validation remain unimplemented; test12/test19 assert acceptance and document the gaps.

* `Header.tokenize_privacy_values` and the `PRIVACY_VALUE_SEPARATOR` / `PRIVACY_VALUE_SEPARATOR_REGEXP` constants, so the typed header and the helper share one RFC 3323 splitting rule.
* `to_h` / `from_h` serialization for all stateful objects: `Dialog`, `Registration::Client`, `RegistrationSet`, `Outbound::Flow`, `Outbound::KeepAlive`, `ReferSubscription`, `Subscription`, and the four transaction FSMs (`InviteClient`, `InviteServer`, `NonInviteClient`, `NonInviteServer`). Every object now exports a JSON-safe Hash with String keys and a version field, and can be reconstructed from that Hash. Adds the 11 objects that were missing from the Redis-ready serialization contract (see `AGENTS.md` -- Redis-ready serialization). `SIPRequest`, `SIPResponse`, and `Result` structs remain pre-existing gaps.

## 0.7.0

### Added

* Typed SIP header classes that RFC extensions require but the registry lacked: `PathHeader` (RFC 3327), `ServiceRouteHeader` (RFC 3608), `AcceptContactHeader` / `RejectContactHeader` / `RequestDispositionHeader` (RFC 3841), `ResourcePriorityHeader` (RFC 4412), and `SecurityClientHeader` / `SecurityServerHeader` / `SecurityVerifyHeader` (RFC 3329), all registered in `STANDARD_FORMAT`.
* `SIPURI#feature_tags` and `SIPURI#feature_tag?` for RFC 3841 feature tags. Tag names are returned as symbols retaining the `+` prefix; the predicate accepts a name with or without it.
* `Header.parse_parameter_string` and `Header.split_entry_params` helpers. Valueless parameters normalize to `"true"`; an angle-bracketed URI is extracted whole so semicolons inside it are not read as parameter delimiters.
* `RSIP::RTP` (RFC 3550/3551), `RSIP::Message::UpdateHelper` (RFC 3311), `RSIP::Outbound` (RFC 5626), and `RSIP::Registration::Client` are now loaded by `require "rsip"`. All four existed under `lib/` but were reached by no `require`, so their constants were undefined at runtime.

### Changed

* `ContactHeader` merges `+` feature tag parameters trailing the angle brackets onto the parsed `SIPURI`, so `SIPURI#feature_tags` reaches them. RFC 3840 Section 9 carries feature tags as Contact header parameters rather than URI parameters. Non-feature parameters such as `expires` and `q` are unaffected.
* `ContactHeader` splits entries with `Header.split_header_values` instead of a bare comma split, so a comma inside a quoted display name no longer splits one contact into two.
* `test/output.txt` (8.7 MB of benchmark output) is no longer tracked; it is now gitignored.
* Dev dependency constraints loosened from `~>` to `>=` (`rspec`, `async`, `async-io`, `async-websocket`, `io-event`) so the agent tier tracks current async releases.

### Fixed

* `bundle exec rspec` ran zero examples and exited 1. `spec/lib/rsip/rtp_spec.rb` and `spec/lib/rsip/message/update_helper_spec.rb` referenced constants no `require` defined, and the resulting load errors aborted RSpec before any example ran, failing every CI job.

### Documentation

* `AGENTS.md` rewritten: stale class inventory and dependency list replaced by pointers to `docs/architecture_blueprint.md` and the gemspec, change-hygiene rules consolidated, and a completion checklist added.
* `CLAUDE.md` reduced to a pointer at `AGENTS.md`, so the two files can no longer disagree.
* `docs/architecture_blueprint.md` refreshed against the current tree: added `TelURI`, the request helper family, `Subscription`, `ReferSubscription`, `RegistrationSet`, the `RSIP::Resolver` selection modules, and `Transaction::Layer`.

## 0.6.3

### Added

* RFC 3261 Section 12 dialog state machine (`RSIP::Dialog`) with `from_uac`/`from_uas` factories, request routing, loose/strict routing fallback.
* RFC 3261 Section 17 pure transaction FSMs (`RSIP::Transaction::InviteClient`, `InviteServer`, `NonInviteClient`, `NonInviteServer`) with `Result` value objects -- no I/O.
* RFC 3261 Section 7.4 message body handling (`RSIP::Message::Body`) with `text_body`, `parsed_body`, `content` helpers.
* RFC 3261 Section 7.5 message framing module (`RSIP::Message::Framing`) with CRLF validation.
* RFC 3261 Section 22.2 / RFC 7616 digest auth (`RSIP::Auth::DigestChallenge`, `DigestResponse`) for 401/407 challenge/response.
* RFC 3261 Section 16 proxy helpers (`RSIP::Proxy::ViaHelper`, `StatelessForwarder`) for Via add/remove/validate, Record-Route, Max-Forwards.
* RFC 3261 Section 10 in-memory registrar with REGISTER processing and binding lookup.
* RFC 3261 ABNF grammar rule system (`RSIP::Grammar`) -- token/rule/choice/sequence combinators with `define_rule`, `rule`, `validate`.
* RFC 3263 DNS transport resolution: `TransportSelector`, `SRVResolver`, `FailoverCache` for NAPTR/SRV/A/AAAA lookups.
* RFC 3261 response code class (`RSIP::ResponseCode`) with status category predicates.
* RFC 4566 minimal SDP parser (`RSIP::SDP`) for media line and codec extraction.
* RFC 8224/8225/8588 SHAKEN/STIR PASSporT and Identity helpers (`RSIP::Auth::ShakenStir`).
* RFC 3262/3515/4028/3265/3428/3581/6026/3264/8866/8760/7118 helpers: PRACK, Refer, Session-Timer, Event/Subscription-State, MESSAGE, rport, GRUU.
* Typed SIP header classes for Privacy, Replaces, History-Info, Diversion, Refer-Sub, Path, Service-Route, Accept-Contact, Reject-Contact, Request-Disposition, Resource-Priority, Security-Client/Server/Verify, SIP-ETag, SIP-If-Match.
* `SIPRequest` telecom predicates: `dialcode`, `ani`, `rn`, `npdi`, `prefix`, `transaction_id`, `call_id`.
* `SIPRequest#to_sip_string` / `SIPResponse#to_sip_string` serialization.
* `RSIP::Tree` / `RSIP::CharTree` -- n-ary tree and character trie for prefix routing/pricing.
* Copilot instructions and agent skills for code review, conventional commits, shell, security, performance, and Ruby MCP server generation.

### Changed

* **Minimum Ruby version raised to 3.0** -- core tier now requires Ruby >= 3.0 (previously >= 2.4). Agent tier unchanged at >= 3.3.
* `SIPURI#regenerate` refactored -- eliminated double-allocation pattern.
* `SIPRequest#request_uri` memoization -- fixed inverted `reload` parameter logic.
* `SIPRequest#body` / `SIPResponse#body` memoized -- avoids re-splitting on every call.
* `Parser.parse_uri` ASCII fast-path -- clean ASCII URIs skip UTF-8 normalization (3 fewer allocations).
* `SIPURI#npdi?` / `SIPUser#npdi?` constant lookup -- replaces per-call array allocation.
* `SIPRequest#_top_via_branch` O(1) hash lookup -- replaces linear `each_pair` scan.
* Frozen regex constants across `Parser`, `Header`, `Message` for hot-path performance.
* Shared frozen `EMPTY_OPTIONS` sentinel -- avoids per-call hash allocation.
* Ruby 3.4 compatibility -- upgraded deps, removed deprecated APIs, fixed parser input mutation.
* `STRICT_REQUEST_METHODS` derived from `Parser`, `CANONICAL_SIP_VERSION` frozen.
* Removed stale `Naming/PredicatePrefix` block from `.rubocop_todo.yml`.
* All project rules consolidated from `CLAUDE.md` into `AGENTS.md`.

### Fixed

* `RACK_REGEXP` zero rseq parsing.
* `refer_to_uri` whitespace normalization.
* `RSeq` regexp anchoring.
* `session_timer` doc/nil coercion.
* Gemspec/Gemfile dependencies to unblock test suite on modern Ruby.
* YARD module-method references in `SessionTimerHelper`.

### Infrastructure

* Migrated 18 agent skills from `.github/skills/` to `.agents/skills/` -- agent-agnostic layout.
* CI matrix updated to Ruby ["3.0", "3.2", "3.3", "3.4"] (removed 2.4, 2.7).
* Updated `README.md` and `docs/README.md` references to point at `AGENTS.md`.
* Trimmed `.github/copilot-instructions.md` and `.github/instructions/` to point at `AGENTS.md`.

### Documentation

* Comprehensive YARD documentation with RFC citations across all public APIs.
* RFC implementation audit with priority ordering and status tracking.
* RFC source text archive.
* Architecture blueprint (C4 model) documenting core and agent tiers.
* Benchmarking guide with CRuby/YJIT/JRuby comparisons.


## 0.6.1

### Changed

* **Performance: `parse_uri` ASCII fast-path** -- clean ASCII SIP URIs (the common case) now skip the three-step UTF-8 normalization pipeline, eliminating 3 unnecessary string allocations per URI parse. Non-ASCII, percent-encoded, and plus-encoded URIs continue through the full normalization path.
* **Fix: `SIPRequest#request_uri` memoization** -- the `reload` parameter logic was inverted: the default call (`reload=false`) was re-parsing the URI on every call instead of returning a cached value. The result is now memoized after the first call; pass `reload: true` to force re-parsing.
* **Performance: `body` memoization** -- `SIPRequest#body` and `SIPResponse#body` now memoize their result using `defined?(@body_cache)` to handle both nil and empty-string cases without re-splitting the raw data string on every call.
* **Performance: `EMPTY_OPTIONS` sentinel** -- `Parser.parse_uri`, `parse_request_line`, `parse_response_line`, and `Message.parse` share a single frozen `HashWithIndifferentAccess` sentinel for the common no-options call, avoiding per-call allocation.
* **Performance: `SIPURI#npdi?` and `SIPUser#npdi?`** -- replaced the `(%w[yes true] << nil).include?(...)` pattern (which allocates a new Array on every call) with a frozen `SIPURI::NPDI_TRUTHY_VALUES` constant.
* **Performance: `SIPURI#user` in-place normalization** -- if the `:user` attribute is stored as a Hash (e.g., after `SIPURI.new` with a plain hash), it is converted to a `SIPUser` instance and stored back in-place on first access, so subsequent calls return the already-boxed object with no further allocation.
* **Performance: `SIPRequest#_top_via_branch`** -- replaced a linear `each_pair` scan (with per-iteration `key.to_s.downcase` comparisons) with a direct O(1) hash lookup `params["branch"] || params[:branch]`.
* **Performance: frozen regex constants** -- `Header::LINE_MATCH_REGEXP`, `Header::ViaHeader::VIA_BASE_REGEXP`, `Header::ViaHeader::VIA_PARAM_REGEXP`, `Message::CONTINUATION_LINE_REGEXP`, `Message::VIA_HEADER_PREFIX_REGEXP`, and `Message::VIA_HOP_SPLIT_REGEXP` are now frozen, preventing potential re-compilation.
* **Cleanup: inline regex constants in `Message`** -- the three regexes used inside hot header-iteration loops (`_unfold_header_lines`, `_expand_via_hops`) are now module-level frozen constants instead of anonymous inline literals.
* **Cleanup: removed dead code** -- two unused `_ = ...` variable assignments in `Message.parse` were removed.
* **`SIPURI#regenerate` refactor** -- eliminated a double-allocation pattern `(condition ? a : b).clone`; each attribute is now cloned at the branch that needs it, making control flow clearer with no semantic change.

### Fixed

* `SIPRequest#request_uri` now correctly memoizes the parsed URI on first access and only re-parses when `reload: true` is explicitly passed. Previously the `reload` parameter was inverted: the default case always re-parsed, making repeated calls (e.g., `rn`, `npdi?`, `dialcode`, `ani`) each re-invoke the parser.

## 0.6.0

### Added

* **Agent Tier (Opt-in, Ruby 3.3+)**: New optional user agent tier (`require "rsip/agent"`) for full SIP UA functionality
* `RSIP::Agent` -- main agent class with `run` (blocking), `start` (background thread), `stop(timeout)` lifecycle, and thread-safe `send_message` API
* `RSIP::Agent::Configuration` -- block-based DSL for agent config with nested `sip`, `transport`, and `logging` sections; eager validation; supports `RSIP::Agent.from_config(path)` YAML loading with optional override block
* `RSIP::Agent` event system: `on(event_name, &block)`, `emit(event_name, *args)`, `emit_async(event_name, *args)` with ordered multi-handler dispatch and exception isolation; supported events: `:registered`, `:registration_failed`, `:message`, `:message_sent`, `:message_failed`, `:unregistered`, `:transport_up`, `:transport_down`
* `RSIP::Registration::Client` -- pure state machine for RFC 3261 REGISTER lifecycle: UNREGISTERED → REGISTERING → REGISTERED → REFRESHING → UNREGISTERING; handles 401/407 digest auth challenges (max 3 retries); auto-refresh at `expires/2`; generates unique call-ids and CSeq
* `RSIP::Outbound::Flow` -- tracks transport connections with unique flow tokens; monitors creation, last-activity timestamps, and failure state (RFC 5626)
* `RSIP::Outbound::KeepAlive` -- CRLF keep-alive timer for TCP/WSS connections; default 25s interval; suppresses keep-alive on pending transactions; transport-aware (UDP disabled)
* `RSIP::Outbound` negotiation -- Contact header `+sip.instance` and `reg-id` parameters (RFC 5626 Section 6.2); outbound support detection via `Supported`/`Require` headers; explicit non-outbound fallback
* Full end-to-end workflow tests covering agent lifecycle, YAML config loading, concurrent message sends, event ordering, error isolation, thread safety, and configuration validation
* Comprehensive security review with threat model documentation in `docs/SECURITY.md` covering credential handling, URI injection prevention, DOS limits, thread-safety, signal handling, and error message leakage

### Changed

* Agent tier requires Ruby >= 3.3 and async gems (`async ~> 2.0`, `async-io ~> 1.0`, `async-websocket ~> 0.26`, `io-event ~> 1.0`). Core tier remains Ruby >= 3.0 compatible with no new dependencies.
* `RSIP::Agent::Configuration` and `Agent` classes override `inspect` to prevent credential exposure in debug output

### Security

* Configuration validation is eager: all errors collected and reported together; URIs validated via core RSIP parser; YAML loading blocks aliases via `Psych.safe_load(aliases: false)`
* Credentials never logged in debug output; `inspect` methods overridden to hide internal state
* Max 3 registration auth retries prevents infinite loops on bad credentials; configurable timeouts (default register_expires: 3600s, keep_alive: 25s)
* Thread-safe message/event queues protected by Mutex/ConditionVariable; `send_message` safe from any thread; handler exceptions isolated from run loop

## 0.5.0

### Added

* `RSIP::Message.lazy_parse` -- explicit lazy-parse alias for `RSIP::Message.parse`; signals to callers that header values will rarely or never be accessed
* `RSIP::Message.deep_parse` -- eager-parse entry point; parses the message and immediately materializes all header values via `force_parse!`
* `SIPRequest#force_parse!` and `SIPResponse#force_parse!` -- force all header `parsed_value` results to be computed eagerly; idempotent; returns `self`
* `SIPRequest#fully_parsed?` and `SIPResponse#fully_parsed?` -- returns `true` when every header has been parsed (manually or via `force_parse!`)
* `SIPRequest#to_h` and `SIPResponse#to_h` -- deep plain-Ruby hash of the entire message; all SIP URI objects converted via `SIPURI#to_h`; multi-occurrence headers represented as Arrays; safe for JSON serialization
* `SIPURI#to_h` -- plain hash with String keys: `"schema"`, `"user"`, `"password"`, `"host"`, `"port"`, `"params"`, `"headers"`, `"full"`
* `SIPURI::SIPUser#to_h` -- plain hash with String keys: `"user"`, `"params"`, `"full"`
* `ParsedValue#to_plain` -- recursively converts a wrapped parsed value to plain Ruby; `SIPURI` and `SIPUser` objects are converted via their `to_h` methods; Arrays and Hash values are recursively processed
* `Header::AllowEventsHeader` -- typed header class for `Allow-Events` (RFC 3265 Section 7.2.2); parses comma-separated event package names into an Array of strings; compact form `u`
* `Header::SessionExpiresHeader` -- typed header class for `Session-Expires` (RFC 4028 Section 4); parses delta-time as Integer plus optional `;refresher` and other params into `{ "expires" => Integer, "params" => Hash }`; compact form `x`
* `RSIP::Message::MessageHelper` -- RFC 3428 Section 4 MESSAGE request builder; `build_message` (aliased as `build`) constructs a `SIPRequest` with method `MESSAGE`, correct `CSeq` token, and auto-computed `Content-Length`; defaults `Content-Type` to `text/plain`
* `RSIP::Transport::UDP` -- UDP socket wrapper; enforces configurable MTU (default 1300 bytes); raises `MessageTooLargeError` on oversized payloads; `send_datagram`, `receive_datagram`, `local_address`, and `close`
* `RSIP::Transport::TCP` -- pooled TCP connection manager; buffers incoming bytes and extracts complete SIP messages by `Content-Length` framing (RFC 3261 Section 18.4); `send_message`, `receive_message`, `close_connection`, `close_all`; supports injected connector for async or test use
* `RSIP::Transport::WebSocket` -- WebSocket transport wrapping `Async::WebSocket::Client`; `connect`, `send_message`, `receive_message`, `connected?`, `close`; supports injected client factory for testing
* `RSIP::Transport::Manager` -- selects UDP or TCP based on payload size vs. `max_udp_bytes` threshold; stamps outgoing Via headers via `RSIP::Proxy::ViaHelper`; `send_request`, `receive_inbound` (adds `received`/`rport` to top Via and optionally matches transactions), and `select_transport`
* `require "rsip/agent"` -- agent-tier entry point; raises `LoadError` on Ruby < 3.3 or missing async gems; loads the full transport layer

### Fixed

* Via headers with multiple comma-separated hops on a single line (RFC 3261 Section 7.3.1) are now correctly expanded into individual `ViaHeader` objects. Previously the second and subsequent hops were absorbed into the `branch` parameter value of the first hop, breaking `transaction_id`, `remove_top_via`, and `validate_top_via` for multi-hop messages.
* Ruby < 2.7 compatibility: replaced `[n..]` endless-range slicing with `[n..-1]` in `RSIP::Dialog`, `RSIP::Message`, `RSIP::Message::Body`, and `RSIP::SDP`; replaced `Hash#transform_keys` with `each_with_object` in `RSIP::Message::Body::MIMEType` for Ruby 2.4 compatibility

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

[Unreleased]: https://github.com/icehook/rsip/compare/v0.13.0...HEAD
[0.13.0]: https://github.com/icehook/rsip/compare/v0.12.0...v0.13.0
[0.12.0]: https://github.com/icehook/rsip/compare/v0.11.1...v0.12.0
[0.11.1]: https://github.com/icehook/rsip/compare/v0.11.0...v0.11.1
[0.11.0]: https://github.com/icehook/rsip/compare/v0.10.0...v0.11.0
[0.10.0]: https://github.com/icehook/rsip/compare/v0.9.5...v0.10.0
[0.9.5]: https://github.com/icehook/rsip/compare/v0.9.4...v0.9.5
[0.9.4]: https://github.com/icehook/rsip/compare/v0.9.3...v0.9.4
[0.9.3]: https://github.com/icehook/rsip/compare/42a027d...v0.9.3
