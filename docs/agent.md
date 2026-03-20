# RSIP Agent Guide

This guide covers the optional agent tier (`require "rsip/agent"`) for lifecycle, callbacks, and MESSAGE sending.

## Requirements

- Ruby `>= 3.3`
- Gems: `async`, `async-io`, `async-websocket`, `io-event`

## Minimal Agent Example

Build a configuration inline, register a single callback, start the agent, send one message,
and stop cleanly.

```ruby
require "rsip/agent/configuration"
require "rsip/agent/lifecycle"
require "rsip/agent/event_loop"
require "rsip/agent/messaging"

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
require "rsip/agent/configuration"
require "rsip/agent/lifecycle"
require "rsip/agent/event_loop"
require "rsip/agent/messaging"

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

Other events are currently implementation-specific hashes and may expand over time.

## Lifecycle

- `agent.run` -- blocking loop, exits on `agent.stop`
- `agent.start` -- non-blocking, starts agent loop in background thread
- `agent.stop` -- thread-safe stop signal and join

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
  - Install required async gems and ensure Ruby `>= 3.3`.
- `Unsupported event: ...`
  - Use one of the documented callback names.
- `Invalid agent configuration: ...`
  - Fix all listed validation errors; validation is eager and aggregated.
- Messages not sent
  - Verify transport integration is wired in your runtime and inspect `:message_failed` payloads.

## See Also

- [transport.md](transport.md) -- detailed transport layer setup and RFC compliance notes
- [security.md](security.md) -- agent tier security model and production recommendations
- [architecture_blueprint.md](architecture_blueprint.md) -- full gem architecture reference
