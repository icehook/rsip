# SIP Extension Helpers

How to build and read the SIP extension methods and headers that carrier and PBX traffic relies
on: PRACK, REFER, UPDATE, SUBSCRIBE/NOTIFY, Replaces, Reason, Privacy, and session timers. Also
covers the two pure subscription state machines that track REFER and event subscriptions.

Everything here loads with the core tier:

```ruby
require "rsip"
```

The core supports Ruby >= 3.0. Examples that use `invite`, `from`, `to`, a dialog, or a response
assume those values have already been parsed or supplied by the application. These fragments
demonstrate individual operations; they are not complete call flows.

No networking, no threads, and no timer scheduler. Helper modules take parsed
messages or plain values and return new objects. Nothing mutates its input except the builders
that explicitly take a `headers_array` to append to.

For which RFC sections are actually covered, see [rfc_index.md](rfc_index.md).

---

## Contents

- [Shared conventions](#shared-conventions)
- [PRACK and reliable provisionals (RFC 3262)](#prack-and-reliable-provisionals-rfc-3262)
- [REFER and call transfer (RFC 3515, 4488)](#refer-and-call-transfer-rfc-3515-4488)
- [Replaces (RFC 3891)](#replaces-rfc-3891)
- [UPDATE (RFC 3311)](#update-rfc-3311)
- [SUBSCRIBE and NOTIFY (RFC 6665)](#subscribe-and-notify-rfc-6665)
- [Subscription state machines](#subscription-state-machines)
- [Session timers (RFC 4028)](#session-timers-rfc-4028)
- [Reason (RFC 3326)](#reason-rfc-3326)
- [Privacy (RFC 3323)](#privacy-rfc-3323)
- [Header policy and payload helpers (RFC 2976 to 8496)](#header-policy-and-payload-helpers-rfc-2976-to-8496)
- [Helper reference table](#helper-reference-table)

---

## Shared conventions

Request builders take the target URI first, then keyword arguments for dialog identity:

The shared convention below applies to UPDATE, REFER, SUBSCRIBE, and NOTIFY. PRACK instead
derives its target and RAck from an existing response and INVITE, as shown in its own section.

```ruby
RSIP::Message::UpdateHelper.build_update(
  "sip:bob@example.com",
  :from    => "<sip:alice@example.com>;tag=a1",
  :to      => "<sip:bob@example.com>;tag=b1",
  :call_id => "c1@example.com",
  :cseq    => 2
)
```

Common keywords across the builders:

| Keyword | Type | Default | Meaning |
| --- | --- | --- | --- |
| `:from` | String | required | From header value, tag included |
| `:to` | String | required | To header value |
| `:call_id` | String | required | Call-ID value |
| `:cseq` | Integer | required | CSeq sequence number |
| `:via` | String, nil | `nil` | Via value without the `"Via: "` prefix |
| `:max_forwards` | Integer | `70` | Max-Forwards value |
| `:additional_headers` | Array | `[]` | Header objects appended after the generated ones |

`Content-Length` is always computed from the body's byte size. Build extra headers with
`RSIP::Message::Header.parse_line("X-Name: value")`.

Header-appending helpers (`add_reason`, `add_privacy`, `add_replaces`, `add_refer_sub`,
`suppress_subscription`) take an Array as their first argument, push a header onto it, and return
the header they pushed. Pass that array as `:additional_headers`:

```ruby
extra = []
RSIP::Message::ReplacesHelper.add_replaces(extra, "c9@example.com", :to_tag => "t1", :from_tag => "f1")
RSIP::Message::ReferSubHelper.suppress_subscription(extra)

invite = RSIP::Message::MessageHelper.build_message(
  "sip:carol@example.com",
  :body => "", :from => from, :to => to, :call_id => call_id, :cseq => 1,
  :additional_headers => extra
)
```

---

## PRACK and reliable provisionals (RFC 3262)

`RSIP::Message::PrackHelper` detects a provisional response that must be acknowledged and builds
the PRACK for it.

```ruby
provisional = RSIP::Message.parse(raw_183)

RSIP::Message::PrackHelper.reliable_provisional?(provisional)
# => true  (1xx other than 100, carrying RSeq, with 100rel in Require or Supported)

prack = RSIP::Message::PrackHelper.build_prack(provisional, original_invite, :cseq => 2)
prack.method  # => "PRACK"
```

The generated request targets the provisional's Contact URI, copies To (with the remote tag),
From, and Call-ID from the provisional, and derives `RAck` from the provisional's `RSeq` plus the
original request's CSeq:

```text
PRACK sip:bob@192.0.2.9 SIP/2.0
From: <sip:alice@example.com>;tag=a1
To: <sip:bob@example.com>;tag=b1
Call-ID: c1@example.com
CSeq: 2 PRACK
RAck: 314 1 INVITE
Max-Forwards: 70
Content-Length: 0
```

The CSeq number is yours to supply; the helper does not track dialog sequence numbers. When the
provisional has no Contact, the To header URI is used as the Request-URI instead.

The server side lives in the INVITE server transaction, not here:

```ruby
txn = RSIP::Transaction::InviteServer.new(invite, :transport => :udp)

# Reliable send starts Timer G (retransmit) and Timer H (PRACK timeout).
result = txn.send_response(response_183, :reliable => true)

# The matching PRACK cancels both.
result = txn.prack_received(prack)
```

`RSeq` and `RAck` are typed headers (`RSeqHeader`, `RAckHeader`), so their parsed values are
available through the normal header path.

---

## REFER and call transfer (RFC 3515, 4488)

### Building a REFER

```ruby
refer = RSIP::Message::ReferHelper.build_refer(
  "sip:bob@example.com",
  :refer_to_uri => "sip:carol@example.com",
  :from         => "<sip:alice@example.com>;tag=a1",
  :to           => "<sip:bob@example.com>;tag=b1",
  :call_id      => "c1@example.com",
  :cseq         => 3
)
```

```text
REFER sip:bob@example.com SIP/2.0
From: <sip:alice@example.com>;tag=a1
To: <sip:bob@example.com>;tag=b1
Call-ID: c1@example.com
CSeq: 3 REFER
Refer-To: <sip:carol@example.com>
Max-Forwards: 70
Content-Length: 0
```

### Reading a REFER

```ruby
RSIP::Message::ReferHelper.refer_request?(refer)  # => true
RSIP::Message::ReferHelper.refer_target(refer)    # => "sip:carol@example.com"
```

`Refer-To` is a typed header (`ReferToHeader`), so `headers_by_key("refer-to")` and
`sip_uris_by_key("refer-to")` both work.

### Suppressing the implicit subscription

RFC 3515 makes every REFER create an implicit subscription. RFC 4488 lets the referrer opt out.

```ruby
extra = []
RSIP::Message::ReferSubHelper.suppress_subscription(extra)   # appends "Refer-Sub: false"
RSIP::Message::ReferSubHelper.add_refer_sub(extra, true)     # or set it explicitly

RSIP::Message::ReferSubHelper.refer_sub_suppressed?(refer)   # => true when "Refer-Sub: false"
```

---

## Replaces (RFC 3891)

`Replaces` targets an existing dialog so the new INVITE takes its place. It is what attended
transfer and call pickup are built on.

```ruby
extra = []
RSIP::Message::ReplacesHelper.add_replaces(
  extra, "call-1@example.com",
  :to_tag => "t1", :from_tag => "f1", :early_only => false
)
# header value: "call-1@example.com;to-tag=t1;from-tag=f1"
```

Reading it back:

```ruby
RSIP::Message::ReplacesHelper.has_replaces?(invite)
# => true

RSIP::Message::ReplacesHelper.replaces_params(invite)
# => { "call_id"    => "call-1@example.com",
#      "to_tag"     => "t1",
#      "from_tag"   => "f1",
#      "early_only" => false }
```

`build_replaces_value` returns the same string without touching a header array, for callers that
assemble headers themselves.

The three parameters map directly onto a `RSIP::Dialog`: `call_id` is `dialog.call_id`, `to_tag`
and `from_tag` are the remote and local tags from the replaced dialog's perspective.

---

## UPDATE (RFC 3311)

UPDATE changes session parameters inside an existing dialog without disturbing its state. The
common use is a mid-call SDP re-offer before the INVITE has been answered.

```ruby
update = RSIP::Message::UpdateHelper.build_update(
  "sip:bob@example.com",
  :from         => "<sip:alice@example.com>;tag=a1",
  :to           => "<sip:bob@example.com>;tag=b1",
  :call_id      => "c1@example.com",
  :cseq         => 2,
  :content_type => "application/sdp",
  :body         => sdp_offer
)

update.method                                       # => "UPDATE"
RSIP::Message::UpdateHelper.update_request?(update)  # => true
```

Omit `:body` for a parameter-only UPDATE; `Content-Length` becomes 0 and no Content-Type is
emitted. RSIP does not sequence the offer/answer exchange for you.

---

## SUBSCRIBE and NOTIFY (RFC 6665)

### SUBSCRIBE

```ruby
subscribe = RSIP::Message::SubscribeNotifyHelper.build_subscribe(
  "sip:bob@example.com",
  :event   => "presence",
  :from    => "<sip:alice@example.com>;tag=a1",
  :to      => "<sip:bob@example.com>",
  :call_id => "sub-1@example.com",
  :cseq    => 1,
  :expires => 3600
)
```

```text
SUBSCRIBE sip:bob@example.com SIP/2.0
From: <sip:alice@example.com>;tag=a1
To: <sip:bob@example.com>
Call-ID: sub-1@example.com
CSeq: 1 SUBSCRIBE
Max-Forwards: 70
Event: presence
Expires: 3600
Contact: <sip:alice@example.com>
Supported: eventlist
Content-Length: 0
```

Contact is derived from the From URI and `Supported: eventlist` is added unless
`:additional_headers` already supplies them. `:expires => 0` is how you unsubscribe.

### NOTIFY

```ruby
notify = RSIP::Message::SubscribeNotifyHelper.build_notify(
  "sip:alice@example.com",
  :event              => "presence",
  :subscription_state => "active;expires=3600",
  :from               => "<sip:bob@example.com>;tag=b1",
  :to                 => "<sip:alice@example.com>;tag=a1",
  :call_id            => "sub-1@example.com",
  :cseq               => 1,
  :body               => presence_document,
  :content_type       => "application/pidf+xml"
)
```

### Reading

```ruby
RSIP::Message::SubscribeNotifyHelper.subscribe?(subscribe)          # => true
RSIP::Message::SubscribeNotifyHelper.notify?(notify)                # => true
RSIP::Message::SubscribeNotifyHelper.event_type(subscribe)          # => "presence"
RSIP::Message::SubscribeNotifyHelper.subscription_state(notify)     # => "active"
```

`subscription_state` returns the bare state token; parameters such as `expires` and `reason` come
from the typed `SubscriptionStateHeader` parsed value. `Event`, `Subscription-State`, and
`Allow-Events` are all typed headers.

---

## Subscription state machines

Two pure state machines track subscription lifetime. Neither performs I/O or runs timers.
`Subscription` event methods return `Result` values with the new state and caller-executed
actions. `ReferSubscription#accepted!` and `#done!` mutate state and return the receiver instead.

### RSIP::Subscription (event subscriptions)

States: `:pending`, `:active`, `:terminated`.

```ruby
sub = RSIP::Subscription.create(:event => "presence", :expires => 3600)
sub.state       # => :active
sub.active?     # => true
sub.event_header # => "presence"  (or "presence;id=abc" when event_id is set)

# Notifier awaiting authorization
pending = RSIP::Subscription.create_pending(:event => "presence")
pending.pending?  # => true

# Refresh SUBSCRIBE
result = sub.subscribe_request(:expires => 1800)
result.state    # => :active
result.actions  # => [{ :type => :accept, :expires => 1800 }]

# Unsubscribe
result = sub.subscribe_request(:expires => 0)
result.state    # => :terminated

# Inbound NOTIFY drives the subscriber side
sub = RSIP::Subscription.create(:event => "presence", :expires => 3600)
result = sub.notify_request(:subscription_state => "terminated")
result.actions  # => [{ :type => :forward_to_subscriber }]
sub.terminated? # => true

# Expiry timer fired
sub = RSIP::Subscription.create(:event => "presence", :expires => 3600)
result = sub.expire
result.actions  # => [{ :type => :send_timeout_notify, :prev_state => :active }]
```

Transitions mutate the receiver in place and the `Result` reports the outcome. A terminated
subscription ignores further events and returns an empty action list.

### RSIP::ReferSubscription (implicit REFER subscriptions)

States: `:active`, `:terminated`. Created when a REFER is accepted.

```ruby
rs = RSIP::ReferSubscription.create(
  :refer_call_id => "refer-1@example.com",
  :refer_cseq    => 2,
  :refer_to      => "sip:carol@example.com"
)

rs.active?        # => true
rs.event          # => "refer;id=2"
rs.event_header   # => "refer;id=2"

# RFC 3515 Section 2.4.5: the NOTIFY body is a message/sipfrag that begins
# with the SIP status line of the referred request.
rs.notify_data(100)          # => "SIP/2.0 100 Trying\r\n"
rs.notify_data(200, "OK")    # => "SIP/2.0 200 OK\r\n"
rs.notify_data               # => "SIP/2.0 100 Trying\r\n"

rs.subscription_state_header              # => "active"
rs.accepted!                              # transfer target answered
rs.done!                                  # => terminates
rs.subscription_state_header("noresource") # => terminated state with a reason
```

RFC 3515 Section 2.4.6: the `id` parameter in `Event` is the CSeq of the REFER the NOTIFY is
correlated with, not the Call-ID, so it is required for the second and later REFERs in a
dialog. Omit `:refer_cseq` only when the state carries just `:refer_call_id`; `event_header`
then emits a bare `refer`. `to_h` records `"refer_cseq"`, and `ReferSubscription.from_h`
restores it from string- or symbol-keyed state.

`RSIP::ReferSubscription.suppressed?(refer_request)` is the class-level check for
`Refer-Sub: false`, so you can skip creating the subscription at all.

---

## Session timers (RFC 4028)

Session timers keep a stale dialog from outliving the media. `SessionTimerHelper` handles the
headers; `RSIP::Dialog` tracks the negotiated values.

### Emitting the headers

```ruby
headers = RSIP::Message::SessionTimerHelper.session_timer_headers(
  :session_expires => 1800,
  :min_se          => 90,
  :refresher       => "uac"
)
# => [SessionExpiresHeader, MinSEHeader]
```

Defaults come from `SessionTimerHelper::DEFAULT_SESSION_EXPIRES` and
`SessionTimerHelper::MIN_SESSION_EXPIRES`. Pass the result as `:additional_headers`.

### Reading them back

```ruby
RSIP::Message::SessionTimerHelper.session_timer_params(invite)
# => { "session_expires" => 1800, "refresher" => "uac", "min_se" => 90 }
```

### Deciding who refreshes and when

```ruby
# Is this side responsible for the refresh?
RSIP::Message::SessionTimerHelper.refresher?(:uac, "uac")   # => true
RSIP::Message::SessionTimerHelper.refresher?(:uas, "uac")   # => false

# Half the interval has elapsed? last_refresh_at is a Time, compared against Time.now.
RSIP::Message::SessionTimerHelper.refresh_required?(last_refresh_at, 1800)
RSIP::Message::SessionTimerHelper.refresh_required?(last_refresh_at, 1800, :refresh_fraction => 0.25)
```

The two clocks differ. `SessionTimerHelper.refresh_required?` takes a `Time` and reads
`Time.now` itself; `Dialog#refresh_due?` below takes two epoch-second integers and compares
only those. Do not pass a `Time` to the dialog method or an Integer to the helper.

### On the dialog

```ruby
dialog = RSIP::Dialog.from_uac(invite, ok_response)

# Reads Session-Expires and Min-SE off one message and stores the result.
dialog.negotiate_session_timer(ok_response)  # => 1800, or nil when no Session-Expires

dialog.session_expires                 # => 1800 (Min-SE floor applied, never below 90)
dialog.refresher                       # => :uac, :uas, or nil
dialog.session_timer_refresh_interval  # => 900 (half of session_expires, rounded up)

# Both arguments are epoch seconds.
dialog.refresh_due?(Time.now.to_i, session_started_at)  # => true / false
```

Send the refresh as an UPDATE or a re-INVITE. RSIP does not send it for you.

---

## Reason (RFC 3326)

The `Reason` header carries why a request was terminated, most usefully a Q.850 cause code on a
BYE or CANCEL.

### Reading

```ruby
# Reason: Q.850;cause=16;text="Normal Clearing"
RSIP::Message::ReasonHelper.q850_cause(bye)      # => 16
RSIP::Message::ReasonHelper.reason_text(bye)     # => "Normal Clearing"
RSIP::Message::ReasonHelper.sip_cause(bye)       # => nil  (no SIP-protocol Reason present)

RSIP::Message::ReasonHelper.reason_causes(bye)
# => [{ "protocol" => "Q.850", "cause" => 16, "text" => "Normal Clearing" }]
```

A message may carry several Reason headers, one per protocol. `reason_causes` returns them all;
`q850_cause` and `sip_cause` pick the one for their protocol and return the integer cause.

### Writing

```ruby
extra = []
RSIP::Message::ReasonHelper.add_reason(extra, :protocol => "Q.850", :cause => 16, :text => "Normal Clearing")
RSIP::Message::ReasonHelper.add_reason(extra, :protocol => "SIP", :cause => 486)
```

Quoting and escaping of `text` are handled for you, including commas and quotes inside the value.

---

## Privacy (RFC 3323)

Privacy is the odd one out among SIP list headers. RFC 3323 Section 4.2 separates its values with
`;`, not `,`:

```text
Privacy-hdr  =  "Privacy" HCOLON priv-value *(";" priv-value)
priv-value   =  "header" / "session" / "user" / "none" / "critical" / token
```

RFC 3325 Section 9.3 adds `id`.

```ruby
# Privacy: id;header
RSIP::Message::PrivacyHelper.privacy_types(invite)   # => ["id", "header"]
RSIP::Message::PrivacyHelper.private?(invite)        # => true
RSIP::Message::PrivacyHelper.id_privacy?(invite)     # => true

extra = []
RSIP::Message::PrivacyHelper.add_privacy(extra, "id", "header")
# appends: Privacy: id;header
```

Tokens are lowercased, so `Privacy: ID;Header` reads back the same way.

`private?` returns false when the header contains the `none` token, which overrides any other
value present.

Reads also accept a comma, because senders emit one and the parse contract is lenient:

```ruby
# Privacy: id, header  -- not RFC-legal, still parsed
RSIP::Message::PrivacyHelper.privacy_types(invite)  # => ["id", "header"]
```

That tolerance is safe here: since Privacy is not a comma-separated list header, RFC 3261
Section 7.3.1 does not allow folding several Privacy headers onto one comma-separated line, so a
comma is always a sender error rather than a legal list. Writes always emit `;`.

The typed `PrivacyHeader` splits the same way, so `parsed_value` agrees with the helper:

```ruby
invite.headers_by_key("privacy").first.parsed_value.object  # => ["id", "header"]
```

---

## Header policy and payload helpers (RFC 2976 to 8496)

These modules arrived with the 0.10.0 extension wave. Each reads or writes one header field, or
one payload layout, and hands every policy decision to the caller: trust, routing, admission,
and the response code are arguments, not assumptions inside the library.

The builders also enforce the parse contract in reverse: they refuse to emit a value that the
parser would reject, so a message built here round-trips.

### INFO (RFC 2976)

INFO carries application data inside an existing dialog. The body format belongs to the
application, so the handler is told which media types it understands.

```ruby
info = RSIP::Message::InfoHelper.build_info(
  "sip:bob@example.com",
  :from         => "<sip:alice@example.com>;tag=a1",
  :to           => "<sip:bob@example.com>",
  :call_id      => "i1@example.com",
  :cseq         => 1,
  :body         => "Signal=5",
  :content_type => "application/dtmf-relay"
)

RSIP::Message::InfoHandler.build_response(
  info, :call_exists => true, :supported_content_types => ["application/dtmf-relay"]
).status_code   # => 200

RSIP::Message::InfoHandler.build_response(info, :call_exists => false).status_code  # => 481
```

Passing no `:supported_content_types` means no body format is understood, so any INFO that
carries a body is answered 415.

### Applying privacy (RFC 3323)

`PrivacyHelper` reads and writes the header. `PrivacyService` performs the intermediary's work on
the header array it is handed.

```ruby
result = RSIP::Message::PrivacyService.apply(
  invite, :contact_uri => "sip:proxy.example.com"
)

result["applied"]                 # => ["header"]
result["failed"]                  # => false
result["message"].serialize       # the sanitized message, ready to send
invite.serialize                  # unchanged: the input is never modified
```

`apply` returns a rebuilt message because `serialize` replays the bytes captured at parse time.
Send `result["message"]`, never the request that went in.

Declaring a level in `supported:` does not apply it. A level that is supported but not performed
here is listed under `result["deferred"]` and stays in the rebuilt Privacy header, so the next
privacy service still sees it. Only levels in `result["applied"]` are removed from the header.
The Request-URI is carried through unchanged.

### Resource priority (RFC 4412)

```ruby
request = RSIP::Message.parse(raw_invite_string)

RSIP::Message::ResourcePriorityHelper.rejection_required?(request, ["wps"])
# => true: the request asks for dsn and this proxy only supports wps

response = request.build_sip_response(417)
header = RSIP::Message::ResourcePriorityHelper.add_accept_priorities(
  response.headers, ["wps.emergency"]
)
header.value   # => "wps.emergency"
```

Without the `resource-priority` option tag in Require or Proxy-Require nothing is rejected: the
request is processed at default priority and the header passes through untouched.

### Publishing event state (RFC 3903)

`RSIP::Publication` is a pure state machine like the transaction FSMs. Each method returns a
`Result` whose `actions` array the caller executes and whose `state` and `etag` it stores.

```ruby
publication = RSIP::Publication.new(:event => "presence")
result = publication.publish("<presence/>")

result.state                 # => :publishing
result.actions.first[:type]  # => :send_publish

publication.receive_response(:status => 200, :etag => "etag-1")
publication.state            # => :published
```

A refused PUBLISH returns to `:published` when an entity-tag is held and to `:initial` when none
is, so the object is never stuck mid-publish.

### telephone-event payloads (RFC 4733)

```ruby
event = RSIP::RTP::TelephoneEvent.new(:event => 5, :duration => 1600, :end_bit => true)

event.serialize.unpack1("H*")                 # => "05800640"

RSIP::RTP::TelephoneEvent.parse(event.serialize).end?   # => true
```

Encoding rejects a zero duration because RFC 4733 reserves it for state reports; decoding
accepts it because receivers meet those reports on the wire.

---

## Helper reference table

| Module | RFC | Entry points |
| --- | --- | --- |
| `RSIP::Message::PrackHelper` | 3262 | `reliable_provisional?`, `build_prack` |
| `RSIP::Message::ReferHelper` | 3515 | `build_refer`, `refer_target`, `refer_request?` |
| `RSIP::Message::ReferSubHelper` | 4488 | `refer_sub_suppressed?`, `add_refer_sub`, `suppress_subscription` |
| `RSIP::Message::ReplacesHelper` | 3891 | `has_replaces?`, `replaces_params`, `build_replaces_value`, `add_replaces` |
| `RSIP::Message::UpdateHelper` | 3311 | `build_update`, `update_request?` |
| `RSIP::Message::SubscribeNotifyHelper` | 6665 | `build_subscribe`, `build_notify`, `subscribe?`, `notify?`, `event_type`, `subscription_state` |
| `RSIP::Message::SessionTimerHelper` | 4028 | `session_timer_headers`, `session_timer_params`, `refresh_required?`, `refresher?` |
| `RSIP::Message::ReasonHelper` | 3326 | `reason_causes`, `q850_cause`, `sip_cause`, `reason_text`, `add_reason` |
| `RSIP::Message::PrivacyHelper` | 3323 | `privacy_types`, `private?`, `id_privacy?`, `add_privacy` |
| `RSIP::Message::PrivacyService` | 3323 | `apply` |
| `RSIP::Message::InfoHelper` | 2976 | `build_info` |
| `RSIP::Message::InfoHandler` | 2976 | `build_response` |
| `RSIP::Message::DiversionHelper` | 5806 | `entries`, `add_diversion` |
| `RSIP::Message::HistoryInfoHelper` | 7044 | `entries` |
| `RSIP::Message::EarlyMediaHelper` | 5009 | `directions`, `directions_for`, `gated?`, `authorization_request?`, `add_early_media` |
| `RSIP::Message::ChargeInfoHelper` | 8496 | `charge_uri`, `forwardable?`, `insertable?`, `strip` |
| `RSIP::Message::SecurityAgreementHelper` | 3329 | `mechanisms`, `select`, `verified?`, `add_client_headers`, `add_security_server`, `strip_sec_agree` |
| `RSIP::Message::TrustedIdentityHelper` | 3325 | `asserted_identities`, `asserted_identity`, `preferred_identity`, `valid_identity?`, `sanitize_untrusted`, `keep_asserted?`, `strip_asserted`, `strip_preferred` |
| `RSIP::Message::ResourcePriorityHelper` | 4412 | `values`, `namespaces`, `valid?`, `understood?`, `rejection_required?`, `add_accept_priorities` |
| `RSIP::Message::CallerPreferences` | 3840, 3841 | `matches?`, `score`, `reject_match?`, `candidate?` |
| `RSIP::Message::ContentLanguageHelper` | 3066 | `tags`, `valid_tags`, `invalid_tags` |
| `RSIP::Publication` | 3903 | `publish`, `refresh`, `modify`, `remove`, `receive_response`, `to_h`, `from_h` |
| `RSIP::RTP::TelephoneEvent` | 4733 | `parse`, `serialize`, `end?` |
| `RSIP::Subscription` | 6665 | `create`, `create_pending`, `subscribe_request`, `notify_request`, `expire` |
| `RSIP::ReferSubscription` | 3515, 4488 | `create`, `accepted!`, `done!`, `notify_data`, `subscription_state_header`, `.suppressed?` |

The CANCEL, BYE, MESSAGE, and OPTIONS helpers are covered in the root
[README.md](../README.md) instead, since they are part of the base protocol rather than an
extension.

---

## See Also

- [../README.md](../README.md) for parsing, URIs, dialogs, transactions, and the base-method helpers
- [rfc_index.md](rfc_index.md) for what each RFC's status actually is
- [architecture_blueprint.md](architecture_blueprint.md) for where these modules sit in the layer
map
- [agent.md](agent.md) for the networking tier that drives these helpers over a socket
