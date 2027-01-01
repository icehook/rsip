# RSIP Agent Guide

Use the optional agent tier to queue SIP MESSAGE requests and run callbacks. To manage
REGISTER, outbound flows, or keep-alives, drive the corresponding Core state machines
from your application; they do not require the agent.

- [Load the agent](#requirements) and [try a MESSAGE without opening a socket](#minimal-agent-example).
- [Connect a network sender](#connect-a-network-sender), [handle callbacks](#callback-reference),
  and [shut down](#lifecycle).
- [Drive REGISTER](#registration-client-rfc-3261-section-10) or
  [restore a registration snapshot](#restore-or-migrate-a-registration-snapshot).
- [Configure the agent from YAML](#yaml-configuration) or [diagnose setup errors](#troubleshooting).

## Requirements

- Ruby `>= 3.3`
- Gems: `async`, `async-websocket`, `io-event`

Declare these optional dependencies in the consuming application's Gemfile. They are development
dependencies in RSIP's gemspec, not dependencies installed automatically for every gem consumer.

The agent is a command/event runtime with a pluggable sender. It does not automatically open
sockets, register an AOR, drive registration timers, or connect a `Transport::Manager`.

`require "rsip/agent"` is the entry point. It gates on the Ruby version, then loads the
configuration, lifecycle, event loop, messaging, and transport files in one call:

```ruby
require "rsip"
require "rsip/agent"
```

Only `RSIP::Transport::WebSocket` actually needs the async gems, through
`Async::WebSocket::Client`. `RSIP::Transport::TLS` and `RSIP::Transport::SCTP` are not loaded
here; require those files yourself (see [transport.md](transport.md)).

Do not add `async-io`: RSIP does not use it. Older releases of that gem require the
`async/wrapper` file that `async` 2.x removed.

## Minimal Agent Example

Build a configuration inline and check that the runner processes one MESSAGE. The default
sender does not perform I/O, so this checks the command loop, not SIP delivery.

```ruby
require "rsip"
require "rsip/agent"

# Build configuration directly without a YAML file.
config = RSIP::Agent::Configuration.build do |c|
  c.sip do |sip|
    sip.aor             = "sip:alice@example.com"
    sip.outbound_proxy  = "sip:proxy.example.com"
    sip.credentials     = { "username" => "alice", "password" => "secret" }
  end
end

agent = RSIP::Agent.new(config)

sent = Queue.new
agent.on(:message_sent) { |payload| sent << payload }
agent.start
begin
  id = agent.send_message("sip:bob@example.com", "hello")
  payload = sent.pop
  puts payload[:id] == id && payload[:to] == "sip:bob@example.com"  # => true
ensure
  agent.stop
end
```

## Connect a Network Sender

To send over the network, [create a transport manager](transport.md#setting-up-a-manager)
and attach it to the agent before starting the runner. This uses the private
`set_transport_sender` integration hook; configuration alone does not install a sender.

```ruby
agent.send(:set_transport_sender, lambda do |request|
  manager.send_request(request, :host => "proxy.example.com", :port => 5060)
end)
```

Set the destination and transport to match your deployment; the manager does not read the
agent's `outbound_proxy` setting. The sender runs on the runner thread. Returning normally
triggers `:message_sent` even if the return value is `false`; raise an exception to report a
send failure. `:message_sent` does not mean a peer received the request or replied to it.

Read responses through your own [receive loop](transport.md#handling-inbound-messages).
Emit `:transport_up` and `:transport_down` when your integration observes a transport change;
the agent does not detect either on its own.

## Callback Reference

Use `agent.on(:event_name) { |payload| ... }`.

The runtime emits these events while processing an outbound MESSAGE:

| Event | Payload | When it fires |
| --- | --- | --- |
| `:message` | `RSIP::Message::SIPRequest` | After building the request, before calling the sender |
| `:message_sent` | `{:id => String, :to => String}` | The sender returns normally |
| `:message_failed` | `{:id => String, :to => String, :error => String}` | The sender raises a `StandardError` |

Your integration may emit `:registered`, `:registration_failed`, `:unregistered`,
`:transport_up`, and `:transport_down` with arguments it defines. For example,
`agent.emit_async(:transport_up, { :transport => :tcp })` queues the application-defined
payload. `on` raises `RSIP::SIPError` for names outside `RSIP::Agent::SUPPORTED_EVENTS`.

A handler that raises does not crash the run loop. The failure is captured instead:

```ruby
agent.handler_errors
# => [{ :event => :message_sent, :error => "NoMethodError", :message => "...", :time => Time.now }]
```

Check it after a run or in a health probe. For sender failures, check `last_message_error`
or handle `:message_failed`. Redact exception details before exporting diagnostics.

`emit` runs handlers immediately in the caller's thread. `emit_async` queues them for the
agent's runner thread. Slow callbacks block whichever thread executes them; queued events and
commands have no configured size limit.

## Lifecycle

- Use `agent.start` for a background runner. It waits for the loop to enter its running
  state, then returns the runner thread.
- Use `agent.run` instead to run the loop in the calling thread until someone signals `stop`.
- Use `agent.running?` to check whether the loop is active.
- Use `agent.stop` to signal the loop and join the background runner if called from
  another thread. If you used `run` directly, `stop` signals it but does not join that thread.

`stop` returns once the timeout elapses even if the loop has not exited, so a stuck handler
leaves the thread alive. Keep handlers non-blocking (see [security.md](security.md)).

The caller owns transport shutdown and external timer cancellation. `stop` does not close
those resources. Do not call it directly from a signal trap, because it uses a mutex; notify
an application thread that can perform shutdown instead.

## Registration and Outbound

`RSIP::Registration::Client`, `RSIP::RegistrationSet`, and `RSIP::Outbound` are pure objects with
no I/O. They load with the **core** tier (`require "rsip"`), so they can be driven and tested
without the agent tier at all. `Registration::Client` event methods return a `Result` whose
`actions` array the caller executes. Registration-set and flow methods update their own state;
they do not all return `Result` objects.

### Registration client (RFC 3261 Section 10)

```ruby
client = RSIP::Registration::Client.new(
  :register_uri => "sip:example.com",
  :username  => "alice",
  :password  => "secret"
)

result = client.register
result.state    # => :registering
result.actions  # => [{ :type => :send_register, :expires => 3600, :cseq => 1,
                #       :authorization => nil, :call_id => "reg-...", :via_branch => "z9hG4bK...",
                #       :contact_params => { "+sip.instance" => "...", "reg-id" => "1" } }]

# After sending the REGISTER, pass the matching response to the state machine.
result = client.receive_response(response)
```

1. For a `:send_register` action, assemble a REGISTER using the action's CSeq, Call-ID,
   Via branch, expiry, and Contact parameters. Your application supplies the AOR, Contact
   URI, transport, and transaction matching.
2. After a 401 or 407, the next send action carries authorization when the challenge can
   be answered. Use `:authorization_header` as the field name (`Authorization` for 401,
   `Proxy-Authorization` for 407) and `:authorization` as the value. Omit the authorization
   field if there is no value. The default retry limit is 3.
3. On a successful registration, schedule the `:start_timer` action's `:refresh_timer` at
   its `:interval_s` (half the effective expiry, rounded down). When it fires, execute the
   actions from `client.timer_fired(:refresh_timer)`. Check `client.outbound_supported?`
   before using outbound flows.
4. To remove the registration, execute the `:send_unregister` action returned by
   `client.unregister`. It has `:expires => 0`. Feed the response back to the client.

### Choose the refresh interval from the REGISTER response

For a successful REGISTER, the client reads the outer `expires` parameter of **its own**
Contact. RFC 3261 Section 10.2.1.1 lets a 200 to a refresh list the other bindings the
address-of-record holds, so another endpoint's lifetime never decides your refresh. Pass
the Contact you registered as `:contact_uri`; without it, bindings whose `+sip.instance`
and `reg-id` are yours are used. A value inside `<...>` or a quoted display name is not a
Contact expiry; an explicitly configured binding that the response does not list falls
back to `Expires`, then to the lifetime that was requested.

A grant of `0` means unregistered; there is no refresh timer. Any positive grant is used
as granted, however short, and the refresh runs at half of it (a one-second grant fires
after half a second). A grant below 60 seconds also emits `:registration_warning` with
`:message => "short_expiry"`, `:original_expires`, `:effective_expires`, and
`:minimum_expires`; treat it as a hint to ask for a longer lease.

A final (non-2xx beyond a challenge) response ends the attempt without dropping a binding
that is still valid. RFC 3261 Section 10.3: the registrar keeps the registration until it
expires, so the client returns to `:registered` with a fresh timer for the remaining
lifetime and reports `:registration_failed` (`:operation => :refresh`) or
`:unregister_failed`. Only once the recorded grant has run out does the client report
`:unregistered`. A challenge to an unregister is answered with the same `send_unregister`
action, so the same Contact, instance, and `reg-id` are withdrawn.

### Restore or migrate a registration snapshot

Version 3 snapshots omit both the password and computed authorization, and record when the
current grant started. Load the password from your application's credential store and pass
it explicitly when restoring a client that needs to answer challenges. To migrate an older
snapshot, replace the stored record with the new `to_h` output:

```ruby
restored = RSIP::Registration::Client.from_h(snapshot, password: registration_password)
replacement_snapshot = restored.to_h
```

`from_h` accepts versions 1 through 3 and raises `ArgumentError` for an unsupported
version, a missing or unknown state, or a stored password with no explicit `password:`.
It never restores saved authorization. An in-flight snapshot never resumes the interrupted
request: a snapshot taken during a refresh or an unregister restores as `:registered`
while the recorded grant is unexpired and as `:unregistered` once it has run out (pass
`now:` to evaluate it against another clock), and a snapshot taken during a first
registration restores as `:unregistered`. Reconnect the transport and register again. See
[persistence and runtime ownership](infrastructure_companions.md).

### Registration set (RFC 5626)

One AOR, several flows, so losing one connection does not make the UA unreachable.

```ruby
set = RSIP::RegistrationSet.new(
  :aor         => "sip:alice@example.com",
  :instance_id => "urn:uuid:f81d4fae-7dec-11d0-a765-00a0c91e6bf6",
  :max_flows   => 2
)

reg_id = set.next_reg_id      # => 1
set.register_flow(reg_id)
# reg-id is an identity, not an index: it only grows. `register_flow` enforces the
# concurrent capacity (active flows), so a failed flow frees its slot for a new id.

set.flow_count    # => 1
set.active_flows  # => [1]
set.reachable?    # => true

set.mark_flow_failed(reg_id)
set.failed_flows  # => [1]
set.reachable?    # => false  (no active flow remains)

set.remove_flow(reg_id)
```

### Flows and keep-alive (RFC 5626)

```ruby
flow = RSIP::Outbound::Flow.new(
  :remote_host => "203.0.113.1", :remote_port => 5060,
  :transport   => :tcp
)

flow.token     # => "flow-c3e0b8af3020ba227ba9238fb320cabe"
flow.active?   # => true
flow.touch!    # record inbound traffic on this flow
flow.mark_failed!("timeout")
flow.failed?   # => true

keep_alive = RSIP::Outbound::KeepAlive.new(:interval_s => 25)
keep_alive.enabled?                # => true
keep_alive.transaction_started     # suppress pings while a transaction is in flight
keep_alive.transaction_finished
keep_alive.tick(Time.now)          # => [] or a list of ping actions
keep_alive.safe_for_idle_timeout?  # => true when no transaction is outstanding
```

`KeepAlive` sends nothing itself. `tick` returns what should be sent; your event loop sends it.

## YAML Configuration

Create `config/rsip-agent.yml` with the required SIP fields:

```yaml
sip:
  aor: "sip:alice@example.com"
  outbound_proxy: "sip:proxy.example.com"
  credentials:
    username: "alice"
    password: "example-password"
transport:
  protocols: [udp, tcp]
  keep_alive: 25
```

The password above is an example value. Keep production credentials out of committed
configuration. Loading configuration validates it; it does not create transports or
connect to the proxy. Load the file:

```ruby
config = RSIP::Agent.from_config("config/rsip-agent.yml")
agent = RSIP::Agent.new(config)
```

Apply overrides after file load:

```ruby
config = RSIP::Agent.from_config("config/rsip-agent.yml") do |c|
  c.transport do |t|
    t.keep_alive = 40
  end
end
```

## Troubleshooting

- `LoadError: RSIP agent tier dependencies are missing`
  - Install `async`, `async-websocket`, and `io-event`, and confirm Ruby `>= 3.3`.
  - If the original error names `async/wrapper`, something has pulled `async-io` back in. It is
    incompatible with `async` 2.x and RSIP does not need it.
- `Unsupported event: ...`
  - Use one of the documented callback names.
- `Invalid agent configuration: ...`
  - Fix all listed validation errors; validation is eager and aggregated.
- Messages not sent
  - Verify a real sender is installed. The default sender reports `:message_sent` without
    sending any bytes. Inspect `:message_failed` and `last_message_error` for sender errors.

## See Also

- [Transport setup](transport.md) for socket configuration and inbound message dispatch.
- [Security model](security.md) for application responsibilities in production.
- [SIP extensions](extensions.md) for Core builders and state machines your application can drive.
- [RFC coverage](rfc_index.md) for implementation status.
