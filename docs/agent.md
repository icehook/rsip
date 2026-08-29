# RSIP Agent Guide

This guide covers the optional agent tier (`require "rsip/agent"`) for lifecycle, callbacks, and MESSAGE sending.

## Requirements

- Ruby `>= 3.3`
- Gems: `async`, `async-websocket`, `io-event`

`require "rsip/agent"` is the entry point. It gates on the Ruby version, then loads the
configuration, lifecycle, event loop, messaging, and transport files in one call:

```ruby
require "rsip"
require "rsip/agent"
```

Only `RSIP::Transport::WebSocket` actually needs the async gems, through
`Async::WebSocket::Client`. `RSIP::Transport::TLS` and `RSIP::Transport::SCTP` are not loaded
here; require those files yourself (see [transport.md](transport.md)).

The `async-io` gem is deliberately not a dependency. It was folded into `async` 2.x, and
`async-io` 1.43 still requires the `async/wrapper` file that `async` 2.x removed, so declaring
both made this entry point raise `LoadError`. Nothing under `lib/` references `Async::IO`.
`spec/agent/entry_point_spec.rb` loads this file in a subprocess to keep it that way.

## Minimal Agent Example

Build a configuration inline, register a single callback, start the agent, send one message,
and stop cleanly.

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

# Wire up a transport sender. Replace the stub lambda with a real send call
# (e.g., Manager#send_request) in production.
agent.send(:set_transport_sender, lambda { |_request| true })

agent.on(:message_sent) { |p| puts "sent #{p[:id]} to #{p[:to]}" }

agent.start
agent.send_message("sip:bob@example.com", "hello")
sleep 0.1
agent.stop
```

## Full Agent Example

Load configuration from a YAML file with a programmatic override, register all lifecycle and
messaging callbacks, send a MESSAGE, and handle transport events.

```ruby
require "rsip"
require "rsip/agent"

# Load from YAML and override keep_alive without editing the file.
config = RSIP::Agent.from_config("config/rsip-agent.yml") do |c|
  c.transport do |t|
    t.keep_alive = 40
  end
end

agent = RSIP::Agent.new(config)

# Register lifecycle callbacks.
agent.on(:transport_up)   { puts "transport up" }
agent.on(:transport_down) { puts "transport down" }

# Register messaging callbacks.
agent.on(:message)        { |req| puts "MESSAGE built call-id=#{req.call_id}" }
agent.on(:message_sent)   { |p|   puts "sent #{p[:id]} to #{p[:to]}" }
agent.on(:message_failed) { |p|   puts "failed #{p[:id]} error=#{p[:error]}" }

# Replace with real transport integration in production.
agent.send(:set_transport_sender, lambda { |_request| true })

agent.start
agent.emit_async(:transport_up)
agent.send_message("sip:bob@example.com", "hello from full example", :content_type => "text/plain")
sleep 0.1
agent.emit_async(:transport_down)
sleep 0.1
agent.stop
```

## Callback Reference

Use `agent.on(:event_name) { |payload| ... }`.

Supported events:

| Event | Payload | Fired when |
|-------|---------|------------|
| `:registered` | Hash | Registration succeeds |
| `:registration_failed` | Hash | Registration fails |
| `:message` | `RSIP::Message::SIPRequest` | A MESSAGE request is constructed |
| `:message_sent` | `{:id => String, :to => String}` | Send path reports success |
| `:message_failed` | `{:id => String, :to => String, :error => String}` | Send path reports failure |
| `:unregistered` | Hash | Unregistration succeeds |
| `:transport_up` | Hash | Transport or flow becomes active |
| `:transport_down` | Hash | Transport or flow fails |

`RSIP::Agent::SUPPORTED_EVENTS` is the authoritative list; `on` raises `RSIP::SIPError` for any
name outside it. Payload shapes other than the two documented above are implementation-specific
hashes and may expand over time.

A handler that raises does not crash the run loop. The failure is captured instead:

```ruby
agent.handler_errors
# => [{ :event => :message_sent, :class => "NoMethodError", :message => "...", :time => ... }]
```

Check it after a run, or in a health probe. It is the only record that a callback failed.

## Lifecycle

| Method | Blocking | Behavior |
| --- | --- | --- |
| `agent.run` | yes | Runs the loop in the calling thread; returns when `stop` is signalled |
| `agent.start` | no | Starts the loop in a background thread and returns |
| `agent.stop(timeout = nil)` | yes | Thread-safe stop signal, then joins the loop thread |
| `agent.running?` | no | True between a successful `start`/`run` and the loop exiting |

`stop` returns once the timeout elapses even if the loop has not exited, so a stuck handler
leaves the thread alive. Keep handlers non-blocking (see [security.md](security.md)).

## Registration and Outbound

`RSIP::Registration::Client`, `RSIP::RegistrationSet`, and `RSIP::Outbound` are pure objects with
no I/O. They load with the **core** tier (`require "rsip"`), so they can be driven and tested
without the agent tier at all. Like the transaction FSMs, every method returns a `Result` whose
`actions` array the caller executes.

### Registration client (RFC 3261 Section 10)

```ruby
client = RSIP::Registration::Client.new(
  :aor       => "sip:alice@example.com",
  :registrar => "sip:example.com",
  :contact   => "sip:alice@192.0.2.1:5060",
  :username  => "alice",
  :password  => "secret"
)

result = client.register
result.state    # => :registering
result.actions  # => [{ :type => :send_register, :expires => 3600, :cseq => 1,
                #       :authorization => nil, :call_id => "reg-...", :via_branch => "z9hG4bK...",
                #       :contact_params => { "+sip.instance" => "...", "reg-id" => "1" } }]

# Feed the registrar's answer back in. A 401/407 produces a second
# :send_register action carrying the computed Authorization header.
result = client.receive_response(response)

client.registered?         # => true after a 2xx
client.outbound_supported? # => true when the registrar echoed the outbound option tag

result = client.timer_fired(:refresh)   # re-REGISTER before expiry
result = client.unregister              # Expires: 0
```

Auth retries stop at `Registration::Client::DEFAULT_MAX_AUTH_RETRIES` (3). Expires is clamped to
at least `MIN_EXPIRES` (60) and defaults to `DEFAULT_EXPIRES` (3600).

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
  :local_host  => "192.0.2.1", :local_port  => 5060,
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

Load config from file:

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
  - Verify transport integration is wired in your runtime and inspect `:message_failed` payloads.

## See Also

- [transport.md](transport.md) for transport layer setup, TLS, SCTP, and RFC compliance notes
- [security.md](security.md) for the agent tier threat model and production recommendations
- [extensions.md](extensions.md) for the SIP extension helpers the agent drives
- [rfc_index.md](rfc_index.md) for RFC coverage and status
- [architecture_blueprint.md](architecture_blueprint.md) for the full gem architecture reference
