# Infrastructure Companions for Production SIP Applications

This document recommends infrastructure systems that integrate with RSIP to build
production-grade, horizontally-scalable SIP applications. It covers four categories:
distributed state tracking, persistent state storage, work queues, and inter-process
message distribution.

RSIP's architecture constraint is explicit (see [Architecture Blueprint](architecture_blueprint.md)):
**core tier** (`require "rsip"`) has no external dependencies beyond ActiveSupport, Hashie,
and phonelib. The **agent tier** (`require "rsip/agent"`) depends only on the `async` gem
family. Companion infrastructure belongs in *application code*, not in the gem itself.
These recommendations assume a companion app or service that *uses* RSIP and chooses its
own backend.

---

## 1. State Trackers / State Machines at Scale

RSIP's state machines — the four transaction FSMs, the subscription state machine, and the
registration set — are **pure Ruby objects** returning `Result` value objects with an ordered
`:actions` array. They perform no I/O. In a single-process deployment, in-memory objects work
perfectly. In a multi-process or distributed deployment, the state must move to a shared store.

### 1.1 The RSIP Pattern

Every state machine follows the same contract:

```ruby
result = transaction.receive_response(response)
result.state     # => :proceeding
result.actions   # => [{ type: :pass_to_tu, response: <...> },
                 #     { type: :start_timer, timer: <...> }]

# The caller *executes* the actions: send messages, schedule timers.
```

This "pure transition → action list" pattern makes RSIP FSMs especially easy to distribute: you
can serialize the state, send it to a remote worker, apply the transition there, and ship the
actions back — the FSM never touches a socket.

### 1.2 Options

| Approach | Methodology | Ruby ecosystem | Atomicity | SIP fit |
|---|---|---|---|---|
| Redis-backed (custom) | Serialize FSM state to Redis hash/JSON, atomic Lua transition scripts | `redis-rb` gem | CAS / Lua | Excellent: TTLs match SIP timers |
| PostgreSQL-backed (custom) | FSM state as DB row, transitions in serializable transaction | `pg`, `sequel` or `activerecord` | Transactional | High durability, higher latency |
| CRDT-based | Conflict-free replicated data types for eventual consistency | No mature Ruby CRDT lib | Eventual | Novel; untested for SIP |
| `state_machines` gem | Declarative DSL, pluggable persistence | `state_machines` v0.6.0 | Action-based | No official Redis backend |
| `aasm` gem | Declarative DSL with `Redis::Objects` | `aasm`, `redis-objects` | Limited | Built-in Redis support |
| `finite_machine` gem | Event-driven micro-FSM | `finite_machine` | None | Lightweight, no persistence |

### 1.3 Recommended: Redis-Backed Custom FSMs

A Redis-backed FSM is the simplest approach that preserves RSIP's pattern. Store the state as a
Redis key, execute transitions in a Lua script for atomicity, and let Redis TTLs handle timer
management.

```ruby
TRANSITION_SCRIPT = <<~LUA
  local key = KEYS[1]
  local expected = ARGV[1]
  local next_state = ARGV[2]

  local current = redis.call("HGET", key, "state")
  if current ~= expected then
    return redis.error_reply("expected state " .. expected .. " but was " .. current)
  end
  redis.call("HSET", key, "state", next_state)
  return redis.call("HGETALL", key)
LUA

def apply_transition(redis, fsm_key, event_proc)
  current = RedisState.load(redis, fsm_key)
  result = event_proc.call(current)  # e.g., txn.receive_response(resp)
  RedisState.save(redis, fsm_key, result.state, ttl: expiry_map[result.state])
  result
end
```

The FSM code stays pure. Only the state load/save boundary touches Redis.

**References:**
- `redis-rb` gem: <https://github.com/redis/redis-rb>
- RSIP Result pattern: [Architecture Blueprint §3.10](architecture_blueprint.md#310-rsiptransaction----state-machine-fsms)

### 1.4 What Production SIP Proxies Do

Kamailio and OpenSIPS both use **shared-memory hash tables** reachable by all worker processes.
State is in-memory, not in an external store:

| Platform | State mechanism | Distribution |
|---|---|---|
| **Kamailio** | `tm` module (transaction), `dialog` module, shared-memory htables | `htable` + `clusterer` module replicating via TCP/binary |
| **OpenSIPS** | Same approach — `tm` for transactions, `dialog` for dialogs, all in shm | Native cluster with `mi_datagram` or `clusterer` |
| **FreeSWITCH** | Calls are FS-managed; no transaction state — only dialog-level | Vertically scaled per box |

Kamailio 5.8 (2025) added `htable` write-back to Redis, bridging the two approaches. The plugin
model uses `htable->set` and `htable->get` callbacks that transparently proxy to Redis or
memcached — the Kamailio config remains unchanged and the backing store is pluggable.

This validates the custom FSM + Redis approach: the pure FSM is the local logic, and the
backing store is a config detail.

**References:**
- Kamailio `tm` module docs: <https://www.kamailio.org/docs/modules/5.8.x/modules/tm.html>
- OpenSIPS transaction module: <https://opensips.org/docs/modules/3.5.x/tm.html>
- Kamailio `htable` + `clusterer`: <https://www.kamailio.org/docs/modules/5.8.x/modules/htable.html>

### 1.5 CRDT-Based Approaches

CRDTs (Conflict-Free Replicated Data Types) would theoretically allow each process to mutate
state independently and merge later — appealing for geo-distributed SIP where latency to a
central store is high. However:

- No mature Ruby CRDT library exists (`ruby_crdt` is proof-of-concept only).
- SIP state is *authoritative*, not *best-effort*. A registration is either valid or expired.
  LWW (last-writer-wins) semantics from CRDTs can silently lose updates from a partition.
- RFC 3261 explicitly requires transactional ordering for registration and dialog state.
- Real-world SIP proxies do not use CRDTs.

**Verdict:** Not recommended for RSIP companion apps in 2026.

---

## 2. Persistent State Storage

SIP applications store three kinds of persistent state:

| State type | Key data | Expiry model | Traffic pattern |
|---|---|---|---|
| **Registration** | AOR → [contact bindings], CSeq, expiry | TTL per binding (300-3600s typical) | Frequent refresh, bounded size |
| **Dialog** | Call-ID, From/To tags, route sets, SDP | Session duration (seconds to hours) | Created per call, moderate churn |
| **Transaction** (audit) | Branch params, CSeq, response sent | Seconds to minutes | High churn, short-lived |

### 2.1 Storage Options

| System | Data model fit | TTL / expiry | Replication | Performance | Ruby client |
|---|---|---|---|---|---|
| **Redis** | Excellent for registration + transaction audit; weaker for dialog (no secondary indexes) | Native TTL per key, passive + active expiry | Master-replica, cluster, Sentinel | 1M+ ops/sec per node | `redis-rb` (well-maintained) |
| **PostgreSQL** | Excellent for all three: relational model with JSONB for contact bindings | CHECK expiry, periodic vacuum | Streaming replication, Patroni | 10k-100k writes/sec | `pg` + `sequel` or `activerecord` |
| **SQLite** | Good for edge/embedded; limited concurrency | Manual cleanup | None (file-level only) | Low | `sqlite3` gem |
| **etcd** | Good for registration (watch + lease); overkill for high-churn transaction audit | Leases (near-native TTL) | Raft consensus, 3-5 nodes | 10k writes/sec | `etcdv3` gem (v0.11.1) |
| **memcached** | Registration only (no durability) | Native TTL | No replication | Very fast | `dalli` gem |

### 2.2 Registration Storage: Redis

A SIP registrar's data model maps directly to Redis:

- Each AOR → set of contacts.
- Each contact → key with TTL matching the server-approved expiry.
- `EXPIRE` on REGISTER refresh; key eviction on timeout.
- Atomic Lua scripts for create-or-renew.

```ruby
module SIPRegistrar
  REGISTER_SCRIPT = <<~LUA
    local prefix  = KEYS[1]
    local aor     = ARGV[1]
    local contact = ARGV[2]
    local expires = tonumber(ARGV[3])
    local binding_key = prefix .. ":binding:" .. aor .. ":" .. contact
    local aor_key     = prefix .. ":aor:" .. aor

    redis.call("SET", binding_key, contact, "EX", expires)
    redis.call("SADD", aor_key, contact)
    redis.call("EXPIRE", aor_key, expires)
    return redis.call("TTL", binding_key)
  LUA

  def self.register(redis, aor:, contact:, expires:)
    redis.eval(REGISTER_SCRIPT, keys: ["sip:reg"], argv: [aor, contact, expires.to_s])
  end

  def self.lookup(redis, aor:)
    aor_key = "sip:reg:aor:#{aor}"
    contacts = redis.smembers(aor_key)
    contacts.each_with_object([]) do |contact, arr|
      key = "sip:reg:binding:#{aor}:#{contact}"
      if redis.exists?(key)
        arr << { contact: contact, ttl: redis.ttl(key) }
      end
    end
  end
end
```

Key considerations:
- **Race condition on unregister:** A delayed `REGISTER` with `Expires: 0` can delete a fresh
  registration. Defend with a token in the binding value (see the Lua-powered
  `DELETE_IF_TOKEN_MATCHES` pattern from the Redis TTL research).
- **Per-contact keys preferred:** A single hash with multiple fields cannot give each contact
  an independent TTL. Use one key per contact.
- **Key expiry != notification:** Redis does not notify the application when a key expires
  (Keyspace Notifications are a firehose — not recommended for high-churn SIP). Use a periodic
  reconciliation sweep for authoritative data.

**References:**
- Redis `SADD` / `EXPIRE` / `TTL`: <https://redis.io/docs/latest/commands/>
- Redis TTL for SIP registration — detailed example: <https://redis.io/docs/latest/develop/use-cases/sip/>
- OpenSIPS Redis backend module: <https://opensips.org/docs/modules/3.5.x/registrant.html>

### 2.3 Dialog Storage: PostgreSQL

Redis can store dialog state (Call-ID → route set), but PostgreSQL is the better choice when
dialogs must survive restarts for billing, call-detail records, or compliance. Dialogs live
longer than transactions; the ACID guarantee matters.

```ruby
# Sequel ORM dialog model
Sequel.migration do
  change do
    create_table(:sip_dialogs) do
      column :call_id,   :text, null: false
      column :from_tag,  :text, null: false
      column :to_tag,    :text, null: false
      column :route_set, :jsonb
      column :state,     :text, default: "early"  # early | confirmed | terminated
      column :aor,       :text                    # for billing association
      DateTime :created_at, default: Sequel::CURRENT_TIMESTAMP
      DateTime :updated_at, default: Sequel::CURRENT_TIMESTAMP

      primary_key [:call_id, :from_tag, :to_tag]
      index :aor
      index :state
    end
  end
end
```

PostgreSQL's `NOTIFY/LISTEN` can wake workers when dialog state changes, avoiding polling:

```ruby
DB.after_commit do
  DB.run("NOTIFY dialog_updated, '#{call_id}'")
end
```

**References:**
- RFC 3261 Section 12 — Dialog state: <https://www.rfc-editor.org/rfc/rfc3261#section-12>
- PostgreSQL `LISTEN`/`NOTIFY`: <https://www.postgresql.org/docs/current/sql-notify.html>

### 2.4 Distributed Consensus: etcd

etcd's Raft-based consensus makes it suitable for the registration store in a multi-active
deployment where two SIP proxies might process REGISTER for the same AOR simultaneously.
The `etcdv3` gem (v0.11.1+, 2025) provides a full gRPC client with lease support.

```ruby
require "etcdv3"

stub = Etcdv3.new(endpoints: ["http://127.0.0.1:2379"])

# Lease with TTL matching SIP expiry
lease = stub.lease_grant(300)
stub.put("sip:#{aor}:#{contact}", contact_json, lease: lease.id)

# Watch for registration changes
stub.watch("sip:#{aor}") do |event|
  # Notify worker of change
end
```

**Verdict:** Recommended only when you need strong consistency across three or more proxies
for the same AOR registration. For most deployments Redis handles this adequately via Lua
script atomicity and the eventual-consistency tolerance of SIP (a few hundred ms of stale
registration data is usually harmless).

**Reference:** `etcdv3` gem: <https://rubygems.org/gems/etcdv3>

---

## 3. Work Queues

RSIP's agent tier already has in-process event and command queues (Array + Mutex +
ConditionVariable). For horizontal scaling, these must become external queues.

The agent run loop drains events and commands on each tick:

```ruby
loop do
  should_stop = @state_mutex.synchronize { ... @state_cv.wait(@state_mutex, 0.05) ... }
  drain_commands   # send queued MESSAGE requests
  drain_events     # dispatch callbacks
  break if should_stop
end
```

Replacing the in-process queues with external ones means the event loop becomes a consumer
of an external queue — the same loop still runs, it just reads from Redis or PostgreSQL
instead of a Ruby Array.

### 3.1 Queue Options

| System | Backend | Delivery guarantee | Retry | Priority | Async gem compatibility |
|---|---|---|---|---|---|
| **Sidekiq** | Redis | Supports ACK + PEL: at-least-once | Built-in, configurable tiers | Per-queue weight | Thread workers; `async` inside jobs |
| **Solid Queue** | PostgreSQL | NOTIFY/LISTEN wake + transactional claim | Built-in | Queue priority | Fiber workers (experimental); thread workers default |
| **Good Job** | PostgreSQL | Advisory lock-based claim | Built-in | `priority` column | Thread workers |
| **Redis Streams** (custom) | Redis | Consumer group ACK + PEL | Custom (XCLAIM) | Manual shard | Perfect; XREADGROUP is non-blocking |
| **RabbitMQ** | Erlang/AMQP | Publisher confirms + consumer ACK | DLQ (dead letter) | Per-queue + QoS | `bunny` is blocking; wrap in thread |

### 3.2 SIP Requirements vs Queue Capabilities

| SIP requirement | Sidekiq | Solid Queue | Redis Streams |
|---|---|---|---|
| at-least-once delivery | ✅ default | ✅ default | ✅ via consumer group ACK |
| Retry with backoff (SIP timeout) | ✅ exponential backoff | ✅ configurable delays | ❌ manual only |
| Dead-letter on max retries | ✅ `sidekiq_retries_exhausted_block` | ✅ `retry_exhausted` | ❌ manual only |
| Priority (INVITE > OPTIONS) | ✅ queue weight + `sidekiq_options priority:` | ✅ queue priority level | ❌ shard-based; no inherent priority |
| Fire-and-forget (ACK, CANCEL) | ✅ with `sidekiq_options retry: false` | ✅ with `retry: false` | ✅ XADD without ACK |
| Non-blocking consumer | Thread-based; async inside job works | Thread-based; fiber mode available | ✅ non-blocking by design |

### 3.3 Recommended: Sidekiq + async Inside Jobs

Sidekiq is the most battle-tested Ruby job processor and its threaded concurrency model
integrates cleanly with RSIP's async-based agent loop. Place `async` *inside* each job
when the job performs concurrent I/O (multiple DNS lookups, parallel HTTP requests):

```ruby
class ProcessSipMessageJob
  include Sidekiq::Job
  sidekiq_options queue: :sip_invite, retry: 3, dead: false

  def execute(serialized_message)
    msg = RSIP::Message.parse(serialized_message)

    if msg.method == "INVITE"
      handle_invite(msg)
    else
      handle_non_invite(msg)
    end
  end

  private

  def handle_invite(msg)
    Async do |task|
      txn = RSIP::Transaction::InviteClient.new(msg, transport: :udp)
      # Parallel DNS resolution + routing lookup
      routes = task.async { lookup_routes(msg.request_uri) }
      auth = task.async { authenticate(msg) }
      # ... continue after both resolve
    end
  end
end
```

Key configuration:
- **Queue per SIP method weight:** High-priority queues for INVITE, low-priority for OPTIONS
  and MESSAGE. Configurable via Sidekiq's weight-based queue ordering.
- **Retry budget:** SIP retries are bounded by Timer B (64*T1 ≈ 32s max). Sidekiq exponential
  backoff exceeds this quickly — configure `sidekiq_retry_in_block` to cap retries within
  SIP timeout windows.
- **No retry for ACK:** ACK is fire-and-forget per RFC 3261; use `retry: false`.

**References:**
- Sidekiq documentation: <https://sidekiq.org/wiki/>
- Sidekiq retry mechanics: <https://sidekiq.org/wiki/jobs/retries>
- RSIP transaction timer values: [Architecture Blueprint](architecture_blueprint.md#3-transaction-arch)

### 3.4 Solid Queue Alternative

Solid Queue is worth considering if the deployment already uses PostgreSQL and you want to
eliminate Redis as an operational dependency. It supports `LISTEN`/`NOTIFY` for near-real-time
wake and `retry_exhausted` callbacks.

```yaml
# config/queue.yml production profile
workers:
  - queues: [sip_invite, sip_default]
    threads: 10
    polling_interval: 0.001  # low interval for SIP responsiveness
```

Caveat: Solid Queue's `polling_interval` cannot reach zero — the minimum practical value is
~1ms. For high-CPS SIP (1000+ INVITE/sec), the polling overhead may become a bottleneck.
Sidekiq's Redis BLPOP-based dispatch has no polling delay.

**Reference:** Solid Queue: <https://github.com/rails/solid_queue>

### 3.5 Custom Redis Streams Consumer

Redis Streams map perfectly onto the `drain_commands` pattern in RSIP's agent loop. The agent
becomes a consumer group member, reading and acknowledging stream entries:

```ruby
def drain_stream(redis, stream:, group:, consumer:)
  entries = redis.xreadgroup("GROUP", group, consumer, stream, ">", count: 10, block: 50)

  entries&.each do |stream_name, messages|
    messages.each do |msg_id, fields|
      process_sip_message(fields["payload"])
      redis.xack(stream, group, msg_id)
    end
  end
end
```

**Advantages:** No polling delay (XREADGROUP blocks), automatic redelivery via PEL, and the
same `redis-rb` client used for registration state. Disadvantage: no built-in retry/dead-letter
— you build those yourself.

**Reference:** Redis Streams documentation: <https://redis.io/docs/latest/develop/data-types/streams/>

### 3.6 Summary: Work Queue Decision Matrix

| Deployment scale | Recommended queue | Why |
|---|---|---|
| Single process, no persistence | In-process queue (RSIP default) | Zero overhead |
| Small cluster (<5 nodes), PostgreSQL shop | Solid Queue | Operational simplicity |
| Medium cluster (5-20 nodes) | Sidekiq | Mature, weighted queues, retry model |
| High CPS (1000+/sec INVITE) | Sidekiq or custom Redis Streams | BLPOP/non-blocking, no polling overhead |
| Edge deployment (no Redis, no PG) | SQLite-backed poller | Lightweight, portable |

---

## 4. Message Queues (Inter-Process SIP Distribution)

While work queues handle *background jobs*, message queues handle *real-time SIP message
distribution*: load-balancing INVITEs to worker pools, routing REGISTERs to the correct shard,
and fan-out NOTIFY events.

SIP imposes strict latency requirements. RFC 3261 recommends 500ms round-trip for INVITE
processing. Every hop adds to that budget. The message queue must operate in the
**sub-millisecond to low-millisecond** range.

### 4.1 Options

| System | Latency (p95) | Routing | Persistence | Ruby client | SIP pattern fit |
|---|---|---|---|---|---|
| **NATS** | 0.3-1.5ms | Subject-based + header matching | Optional (JetStream) | `nats-pure` gem (well-maintained) | Excellent — lightweight, ms-level, pub/sub + request/reply |
| **Redis Pub/Sub** | ~0.1ms | Channel-based | None (no replay) | `redis-rb` | Good for broadcast; no delivery guarantees |
| **Redis Streams** | ~0.3ms | Stream + consumer group | Persistent by default | `redis-rb` | Good for worker groups; no header routing |
| **RabbitMQ** | ~150μs-1ms | Topic/routing-key + header exchange | Durable (message + queue) | `bunny` gem | Very good — header-based routing matches SIP proxy behavior |
| **Kafka** | 2-10ms | Topic + partition key | Durable (log) | `ruby-kafka` or `racecar` | Suitable for CDR streaming; too heavy for real-time signaling |

### 4.2 Recommended: NATS for Real-Time Signaling

NATS is purpose-built for the kind of lightweight, low-latency messaging that SIP needs. Its
subject-based addressing maps naturally to SIP message routing:

```
sip.request.INVITE.>       # All INVITE messages
sip.request.REGISTER.{shard_id}  # Routed REGISTER
sip.response.200.{call_id}  # 200 OK response routing
sip.event.notify.{call_id}  # Event notification
```

Ruby integration example:

```ruby
require "nats/client"

NATS.connect("nats://localhost:4222") do |nc|
  # Subscribe to all INVITE requests
  nc.subscribe("sip.request.INVITE.>") do |msg|
    request = RSIP::Message.parse(msg.data)
    worker_pool.dispatch(request)
  end

  # Request-reply for REGISTER: worker validates, replies with result
  nc.subscribe("sip.request.REGISTER.*") do |msg|
    request = RSIP::Message.parse(msg.data)
    result = registrar.process(request)
    msg.respond(result.to_json)
  end

  # Publish a NOTIFY to all subscribers
  nc.publish("sip.event.notify.#{call_id}", payload.to_json)
end
```

Key NATS capabilities for SIP:
- **At-most-once (core NATS):** For OPTIONS pre-calls and best-effort pings.
- **Exactly-once semantics (JetStream):** For registration updates and billing-critical
  messages.
- **Queue groups:** For load-balanced worker pools — NATS distributes messages across
  workers in the same queue group.
- **Request-reply:** Directly models the SIP transaction pattern (request → one or more
  interim responses → final response).

**References:**
- NATS Ruby client: <https://github.com/nats-io/nats.rb>
- NATS JetStream: <https://docs.nats.io/nats-concepts/jetstream>
- NATS latency benchmarks (2024): <https://nats.io/blog/performance/>

### 4.3 RabbitMQ for Header-Based Routing

RabbitMQ's **header exchanges** let you route based on arbitrary SIP headers — exactly what
a SIP proxy does:

```ruby
require "bunny"

conn = Bunny.new
conn.start

channel = conn.create_channel
exchange = channel.headers("sip_router")

# Bind workers by SIP method
channel.queue("invite_workers").bind(exchange, arguments: {
  "x-match" => "all",
  "method"  => "INVITE"
})

channel.queue("register_workers").bind(exchange, arguments: {
  "x-match" => "all",
  "method"  => "REGISTER"
})

# Publish a SIP request — RabbitMQ routes via headers
exchange.publish(serialized_invite, headers: {
  "method" => "INVITE",
  "call_id" => "abc123"
})
```

**When to choose RabbitMQ over NATS:**
- You need topic-based routing *and* header-based routing together.
- Your team already operates RabbitMQ.
- You need durable message persistence with richer dead-lettering than NATS JetStream.

**Reference:** Bunny gem: <https://github.com/ruby-amqp/bunny>

### 4.4 Redis Pub/Sub for Simple Broadcast

Redis Pub/Sub is the simplest option for broadcasting events — new registration, dialog
termination, system health — to all workers. No persistence, no delivery guarantees, but
effectively zero latency.

```ruby
# Publisher
redis.publish("sip:events", { type: "registration", aor: "alice@example.com" }.to_json)

# Subscriber (in RSIP's agent run loop)
redis.subscribe("sip:events") do |on|
  on.message do |channel, msg|
    event = JSON.parse(msg)
    agent.emit_async(:registration_updated, event)
  end
end
```

**Verdict:** Use for control-plane notifications only (reload routing table, update
configuration). Not for SIP message transport.

### 4.5 Kafka for CDR and Audit Streaming

Kafka is overkill for real-time SIP signaling (2-10ms baseline latency, heavy broker overhead)
but is excellent for **CDR (Call Detail Record) streaming and audit logging** — both of which
SIP applications generate copiously.

```ruby
require "racecar"

class SipCdrConsumer < Racecar::Consumer
  subscribes_to "sip.cdrs"

  def process(message)
    cdr = JSON.parse(message.value)
    CallDetailRecord.create!(cdr)
  rescue ActiveRecord::RecordInvalid => e
    produce_error(message, e)
  end
end
```

Kafka's log-structured storage means CDRs can be replayed for billing audits, and its
partition-based scaling maps to AOR-based sharding (partition 0 handles AORs starting
0-9, partition 1 handles a-f, etc.).

**References:**
- Racecar (Kafka consumer for Ruby): <https://github.com/zendesk/racecar>
- `ruby-kafka` gem: <https://github.com/zendesk/ruby-kafka>

### 4.6 Summary: Message Queue Decision Matrix

| SIP workload | Recommended system | Deployment |
|---|---|---|
| Signaling distribution (INVITE, REGISTER) | NATS (sub-ms, lightweight) | Alongside SIP workers |
| Header-based routing (proxy-style) | RabbitMQ (header exchanges) | Medium-to-large clusters |
| Broadcast (registration events, routing reload) | Redis Pub/Sub | Available wherever Redis is |
| CDR & audit streaming | Kafka (log-based) | Separate consumer group |

---

## 5. Concrete Recommendations

### Tightest Integration: RSIP + NATS + Redis

This is the recommended stack for new production deployments:

```
                   ┌───────────────────┐
  SIP peers ──────▶│  NATS (signaling) │◀───── worker 1
                   │                   │◀───── worker 2
                   │  + JetStream      │◀───── worker N
                   └────────┬──────────┘
                            │
                            ▼
                   ┌───────────────────┐
                   │  Redis (state)    │
                   │                   │
                   │  - FSM snapshots  │
                   │  - Registrations  │
                   │  - Work queues    │
                   │  - Timer state    │
                   └───────────────────┘
                            │
                            ▼
                   ┌───────────────────┐
                   │  PostgreSQL       │
                   │                   │
                   │  - Dialog records │
                   │  - CDR storage    │
                   │  - Auditing       │
                   └───────────────────┘
```

| Layer | Technology | What it stores |
|---|---|---|
| **Signaling transport** | NATS | Real-time SIP message distribution between workers |
| **State & caching** | Redis | FSM snapshots, registration bindings (with TTL), work queues |
| **Persistence & audit** | PostgreSQL | Dialog records, CDRs, billing data, long-term retention |

### Simpler Alternative: PostgreSQL Only

If operational simplicity overrides raw performance, a single PostgreSQL instance can serve
all three roles with an `async`-compatible poller:

| Layer | Technology | What it stores |
|---|---|---|
| **Work queue** | Solid Queue | All SIP method handling as queued jobs |
| **Registration state** | PostgreSQL (JSONB) | AOR → contact bindings with periodic expiry sweep |
| **Dialog persistence** | PostgreSQL (relational) | Dialog records, route sets, billing |
| **Signaling distribution** | NATS or Redis Streams | Message routing (can skip if Solid Queue polling latency is acceptable) |

### Technology Summary Table

| Category | First choice | Second choice | Avoid |
|---|---|---|---|
| State backing | Redis + Lua scripts | PostgreSQL rows | CRDT-based stores |
| Registration store | Redis (TTL per contact) | etcd (lease-based) | memcached alone (no durability) |
| Dialog store | PostgreSQL | Redis (if restarts acceptable) | SQLite (concurrent access) |
| Work queue | Sidekiq | Solid Queue | In-process (multi-process) |
| Signaling message queue | NATS | RabbitMQ | Kafka (for signaling) |
| CDR/audit streaming | Kafka | PostgreSQL (append-only table) | Redis (eviction risk) |

### Architecture Decisions

1. **Keep FSMs pure.** The RSIP state machines never touch infrastructure directly. Wrap them
   in a state-adapter layer that loads state from Redis, calls the pure FSM, and persists
   the new state. This keeps the transition logic testable without infrastructure.

2. **Async for non-blocking I/O only.** The `async` gem is used inside RSIP's agent tier for
   transport I/O. When integrating with Sidekiq or Solid Queue, use threaded workers and
   invoke `async` inside a job only for intra-job I/O fan-out — not for job-level concurrency.

3. **TTL drift is expected.** Redis key expiry is lazy: expired keys may persist briefly until
   Redis runs active expiry (every 100ms per default 10 DBs sampled). Always check the actual
   TTL rather than relying on key presence alone. For precise expiry, add a not-before timestamp
   to the value itself.

4. **Shard registration by AOR.** In a multi-node Redis Cluster, shard registration by AOR
   hash slot (via Redis Cluster's built-in hashing on key names — prefix with
   `sip:reg:{aor}:contact:{contact_id}`). This keeps a single AOR's contacts on one node,
   making Lua scripts safe without the `cluster down` error.

5. **Timers move to the runner.** RSIP's FSMs emit `{ type: :start_timer, timer: <Timer> }`
   actions. In a distributed deployment, schedule these timers via the work queue (e.g.,
   Sidekiq's `perform_at`) or via Redis Keyspace Notifications (with the caveats above). The
   FSM itself stays timer-agnostic.

**See also:**
- [Agent documentation](agent.md) — how RSIP's agent lifecycle and event loop work
- [Transport documentation](transport.md) — UDP, TCP, TLS, WebSocket setup
- [AGENTS.md](../AGENTS.md) — serialization contract (to_h / from_h rules) for Redis-ready objects
- [Architecture Blueprint](architecture_blueprint.md) — module hierarchy and extension patterns
- [Security model](security.md) — threat model and credential handling