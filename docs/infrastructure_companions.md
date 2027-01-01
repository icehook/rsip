# Infrastructure Companions for Production SIP Applications

This explanation describes where persistence, job queues, and message brokers fit around RSIP.
It is for developers operating more than one SIP worker or recovering state after a restart.

RSIP does not include Redis, a database adapter, or a broker client. Infrastructure integration
belongs in the application. The core loads on Ruby >= 3.0; the optional agent tier requires
Ruby >= 3.3. See [the architecture reference](architecture_blueprint.md#two-tier-architecture)
for loading boundaries.

## State machines and their runner

Transaction state machines compute protocol state and return actions. They do not send packets,
start threads, or schedule timers. For example, an application receives a response, passes it to
the matching transaction, and executes the returned actions.

The runner owns:

- Transport connections and the association between a connection and a flow.
- Timer scheduling, cancellation, and delivery to `timer_fired`.
- Routing each request or response to the worker that owns its transaction or dialog.
- Persistence and recovery, including concurrent-update policy.
- Application events, retry limits, and operational metrics.

`RSIP::Transaction::Layer` is an in-memory registry, not a distributed coordinator. The
`RSIP::Agent` command and event queues are also in-process. Adding a broker does not
automatically replace either of them.

See [transaction state
machines](architecture_blueprint.md#310-rsiptransaction------state-machine-fsms)
and [agent lifecycle](agent.md#lifecycle).

## Persistent state

Choose storage according to the lifetime and consistency of each kind of state.

| State | Important properties | Application responsibility |
| --- | --- | --- |
| Registration bindings | Expiry, several contacts per AOR, atomic updates | Remove expired contacts and coordinate writers |
| Dialogs | Call identity, route set, remote target, CSeq | Preserve ordering and recover enough routing state |
| Transactions | Short lifetime, retransmission and timeout state | Keep one owner and deliver each timer to it |
| Flow metadata | Connection identity and last activity | Reconnect after failure; a stored token is not a socket |
| CDRs and audit events | Retention, replay, idempotent writes | Define durable records independently of live SIP state |

A key/value store can hold short-lived snapshots. A relational database can hold dialog records
and audit data. Using one store for both is an application choice, not an RSIP requirement.

### Structured snapshots and wire messages

Use `to_h` for structured state and `to_sip_string` for a SIP wire message. The example URI
contains no password. A general URI export can contain credentials in both `password` and
`full`; choose what to persist explicitly, and use an allowlist for structured logs. See
[message export](api_reference.md#to_h) for other fields the export can retain.

```ruby
require "rsip"
require "json"

uri = RSIP::Message::Parser.parse_uri("sip:alice@example.com;transport=udp")
stored = JSON.generate(uri.to_h)
restored = RSIP::Message::SIPURI.new(JSON.parse(stored))
restored.host  # => "example.com"
```

Check the reconstruction API for the specific class. `Dialog.from_h` and
`Registration::Client.from_h` accept their exported state. Version 3 registration snapshots
omit the password and computed authorization and record when the current grant started. See the
[registration migration instructions](agent.md#registration-client-rfc-3261-section-10).
A constructor accepting keyword arguments is not necessarily a snapshot loader.
Do not assume every class accepts
`new(**snapshot)`, particularly after JSON has converted keys to strings.

Transaction `Result` objects use Ruby Struct's symbol-keyed `to_h`. Their action arrays may
contain message or timer objects. An application needs an explicit encoding for those objects;
passing an arbitrary result directly to JSON is not a portable persistence contract.

Preserve a snapshot's version field when present. Add a version to an application-owned envelope
when coordinating state migrations across releases. Exclude sockets, handlers, mutexes, and
condition variables from stored domain state.

### Registration snapshot migration

`Registration::Client#to_h` writes version 3. The export omits the password and the computed
authorization value, so a store does not hold a credential after a registration expires, and it
records when the current grant started. Restore with the password from the application's
credential store:

```ruby
restored = RSIP::Registration::Client.from_h(snapshot, password: registration_password)
replacement_snapshot = restored.to_h
```

Versions 1 through 3 are accepted. A snapshot that carries a password requires an explicit
`password:` argument, and an unknown state or unsupported version raises `ArgumentError`.
Restore never reuses a stored authorization value, so the next challenge is answered anew. An
interrupted operation is not resumed: a snapshot taken during a refresh or an unregister restores
as `:registered` while the recorded grant is unexpired and as `:unregistered` once it has run
out, and one taken during a first registration restores as `:unregistered`.

### Ownership and concurrent updates

Assign each transaction to one active runner. If several workers can update the same registration
or dialog, use an application-level lock, compare-and-set operation, or database transaction.
Otherwise two workers can both load the same state and overwrite each other's next transition.

Persist enough metadata to detect duplicate delivery. Decide how to handle a crash between
persisting state and sending the resulting SIP message. An outbox can coordinate durable state
and pending work, but it still needs duplicate handling at the consumer.

### Expiry and timer recovery

A storage TTL removes stale data; it does not deliver a SIP timer event. Store a timer deadline
alongside the owner and timer name, and recover overdue deadlines after a restart according to
application policy.

Do not depend on key-expiry notifications as the sole timer source. A missed notification must
not leave a transaction active indefinitely. A runner must also cancel or ignore obsolete timer
events after a state transition.

## Work queues

Separate background work from latency-sensitive SIP transaction handling.

| Work | Queue considerations |
| --- | --- |
| CDR enrichment and reporting | Durable jobs, idempotent processing, application retry policy |
| Credential refresh outside a call path | Bounded timeouts and cache-aware retries |
| Live SIP request processing | Transaction ownership, ordering, and protocol deadlines |
| Timer delivery | Explicit deadline, timer identity, cancellation, and recovery |

An application can use a Ruby job processor, database-backed queue, or broker consumer.
Configure and test the chosen client's delivery and retry behavior in that application.
RSIP supplies no Sidekiq, Solid Queue, Redis Streams, or broker adapter.

Queue retries and SIP retransmissions are separate mechanisms. Replaying a failed application
job can repeat a state transition or send, so do not blindly retry an entire SIP workflow.
Keep the transaction's retransmission and timeout decisions in its state machine.

Blocking queue reads and slow callbacks must run outside the agent's run-loop thread.
`emit_async` queues an event; it does not create a separate worker for the handler.

## Message distribution between workers

A broker can carry serialized SIP messages and application metadata between workers. It does
not replace the SIP transport connection to the peer.

Keep these concerns separate:

- **Routing:** choose the owner using transaction, dialog, or registration identity.
- **Ordering:** preserve the order required by that owner.
- **Acknowledgment:** decide when processing is durable enough to acknowledge delivery.
- **Duplicates:** deduplicate application events and tolerate protocol retransmissions.
- **Recovery:** handle owner failure without leaving two active runners for the same state.

Pub/sub without replay can serve best-effort control-plane notifications. Durable streams or
queues can carry recoverable work. An append-only event log can serve CDRs and audit history.
Select and measure the service against the application's requirements; this repository does
not provide comparable broker latency measurements.

A broker's delivery guarantee is not an end-to-end guarantee for SIP side effects. A worker can
send a packet and fail before acknowledging the broker message. Registration, billing, and call
control therefore need their own duplicate and recovery policies.

## Deployment boundaries

A single-process deployment can use an in-memory transaction registry and application-owned
timers. A multi-worker deployment additionally needs an ownership strategy and a way to route
messages and timer events to that owner.

Keep the integration behind application adapters:

```text
SIP peer -> transport -> owning runner -> RSIP state machine
                             |
                    persistence and timers
                             |
                 optional queue or message broker
```

The runner executes actions returned by RSIP. Storage adapters persist domain snapshots.
Transport adapters own their sockets and close them explicitly during shutdown.
No companion service is required merely to parse or build SIP messages.

## See Also

- [Architecture reference](architecture_blueprint.md) for module boundaries and state machines
- [Agent guide](agent.md) for lifecycle, callbacks, and the sender integration hook
- [Transport guide](transport.md) for SIP sockets and framing
- [Security model](security.md) for implementation limits and application responsibilities
- [Serialization conventions](../AGENTS.md#redis-ready-serialization) for repository expectations
