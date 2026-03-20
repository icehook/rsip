# RSIP Agent Guide

This guide covers the optional agent tier (`require "rsip/agent"`) for lifecycle, callbacks, and MESSAGE sending.

## Requirements

- Ruby `>= 3.3`
- Gems: `async`, `async-io`, `async-websocket`, `io-event`

## Minimal Agent Example

See [docs/example-minimal.rb](docs/example-minimal.rb) for a small start/send/stop flow.

## Full Agent Example

See [docs/example-full.rb](docs/example-full.rb) for:

- YAML config loading with override
- Callback registration
- Background lifecycle control
- MESSAGE sending and success/failure handling

## Callback Reference

Use `agent.on(:event_name) { |payload| ... }`.

Supported events:

- `:registered` — fired when registration succeeds
- `:registration_failed` — fired when registration fails
- `:message` — fired when a MESSAGE request is constructed
- `:message_sent` — fired when send path reports success
- `:message_failed` — fired when send path reports failure
- `:unregistered` — fired when unregistration succeeds
- `:transport_up` — fired when transport/flow becomes active
- `:transport_down` — fired when transport/flow fails

Payload patterns:

- `:message`: `RSIP::Message::SIPRequest`
- `:message_sent`: `{:id => String, :to => String}`
- `:message_failed`: `{:id => String, :to => String, :error => String}`
- Other events are currently implementation-specific hashes and may expand over time.

## Lifecycle

- `agent.run` — blocking loop, exits on `agent.stop`
- `agent.start` — non-blocking, starts agent loop in background thread
- `agent.stop` — thread-safe stop signal and join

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
