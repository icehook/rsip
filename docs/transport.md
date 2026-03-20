# RSIP Transport Layer

Transport is an optional component for SIP message transmission via UDP, TCP, and WebSocket connections. It implements RFC 3261 Section 18 (Transport) and RFC 3263 (Locating SIP Servers via DNS).

**This component requires Ruby 3.3+** and is loaded via `require "rsip/agent"`, not via the core `require "rsip"`.

## Overview

The Transport layer provides:

- **UDP**: Datagram transport with MTU (Maximum Transmission Unit) guard
- **TCP**: Stream transport with connection pooling and Content-Length framing
- **WebSocket**: WSS (WebSocket Secure) transport via async-websocket
- **Manager**: Orchestrator for automatic transport selection, Via stamping, and message dispatch

## Basic Usage

### Setting Up a Manager

```ruby
require "rsip/agent"

udp = RSIP::Transport::UDP.new("192.168.1.10", 5060, :mtu => 1300)
tcp = RSIP::Transport::TCP.new
manager = RSIP::Transport::Manager.new(
  { :udp => udp, :tcp => tcp },
  :sent_by => "192.168.1.10:5060",
  :max_udp_bytes => 1300
)
```

### Sending a Request

```ruby
# Parse a SIP request
invite = RSIP::Message.parse(sip_invite_string)

# Send with automatic transport selection (UDP for small, TCP for large)
result = manager.send_request(invite, :host => "proxy.example.com", :port => 5060)

puts "Sent via #{result[:transport]} to #{result[:host]}:#{result[:port]}"
puts "Via header: #{result[:request].headers_by_key("via").first.value}"
```

### Handling Inbound Messages

```ruby
# Receive a datagram (e.g., from UDP socket)
data = udp_socket.recvfrom(65535)[0]

# Process the message
result = manager.receive_inbound(data, :source_host => "203.0.113.5", :source_port => 62345)
message = result[:message]
transaction = result[:transaction]

case message
when RSIP::Message::SIPRequest
  puts "Received request: #{message.method} to #{message.request_uri}"
when RSIP::Message::SIPResponse
  puts "Received response: #{message.status} #{message.reason}"
end
```

### Transport Selection

By default, the Manager selects transport based on message size:

```ruby
# Small message (< max_udp_bytes) uses UDP
small_invite = RSIP::Message.parse("INVITE sip:alice@example.com SIP/2.0\r\nContent-Length: 0\r\n\r\n")
transport = manager.select_transport(small_invite)  # => :udp

# Explicit override
transport = manager.select_transport(invite, :transport => :tcp)  # => :tcp (forced)
```

## RFC Compliance

### RFC 3261 - SIP: Session Initiation Protocol

- **Section 8.1.1.1** (Via Header): The Manager automatically stamps the Via header with sent-by address and branch parameter using `Proxy::ViaHelper.add_via`.
- **Section 18.1.1** (UDP): The UDP class implements datagram transmission with MTU guard (1300 bytes default).
- **Section 18.1.2** (TCP): The TCP class implements persistent, framed messaging via Content-Length.
- **Section 18.1.3** (SCTP): Not implemented.

### RFC 3263 - Locating SIP Servers via DNS

The Manager uses message size as a transport selection heuristic: messages larger than `max_udp_bytes` use TCP. For full RFC 3263 (NAPTR/SRV) support, use `RSIP::Message::Resolver` (in the core tier).

### RFC 3581 - An Extension to SIP for Symmetric Response Routing

The Manager automatically normalizes inbound requests by adding `received` and `rport` parameters to the top Via header. This enables the sender to detect and traverse NAT:

```ruby
# Before receive_inbound
Via: SIP/2.0/UDP proxy.example.com:5060;branch=z9hG4bK776asdhds

# After receive_inbound with source_host="203.0.113.5", source_port=62345
Via: SIP/2.0/UDP proxy.example.com:5060;branch=z9hG4bK776asdhds;received=203.0.113.5;rport=62345
```

### RFC 7118 - The WebSocket Protocol as a Transport for the Session Initiation Protocol (SIP)

The WebSocket class implements one-frame-per-message semantics: each `write` sends one SIP message as a single frame, and each `read` receives one frame as a complete message.

## Connection Management

### UDP

UDP sockets are lazily bound on first use. Each UDP instance maintains a single socket:

```ruby
udp = RSIP::Transport::UDP.new("0.0.0.0", 5060)
local = udp.local_address  # Binds socket; returns {:host => "...", :port => ...}
```

### TCP

TCP maintains a connection pool keyed by `(host, port)`. Connections are reused automatically:

```ruby
tcp = RSIP::Transport::TCP.new
socket1 = tcp.connect("proxy.example.com", 5061)
socket2 = tcp.connect("proxy.example.com", 5061)  # Returns cached socket1

# Close a specific connection
tcp.close_connection("proxy.example.com", 5061)

# Close all connections
tcp.close_all
```

TCP detects complete messages using the `Content-Length` header. Partial reads are buffered per-socket automatically.

### WebSocket

WebSocket connections reconnect automatically after `close()`:

```ruby
ws = RSIP::Transport::WebSocket.new("wss://sip.example.com:8443")
ws.send_message(message)  # Connects if not connected
ws.close                   # Closes connection
ws.send_message(message)   # Reconnects automatically
```

## Troubleshooting

### UDP: Message Too Large

```ruby
begin
  udp.send_datagram(large_message, "proxy.example.com", 5060)
rescue RSIP::Transport::UDP::MessageTooLargeError => e
  puts "UDP failed: #{e.message}, retrying with TCP"
  tcp.send_message(large_message, "proxy.example.com", 5061)
end
```

**Solution**: Increase the MTU with `:mtu => 2000` or switch to TCP for messages > 1300 bytes.

### TCP: Connection Pooling Issues

If a connection unexpectedly closes, the pool returns a closed socket. The TCP class checks `respond_to?(:closed?)` for compatibility with test doubles; real sockets raise errors on write to closed sockets. Handle with:

```ruby
begin
  tcp.send_message(message, "proxy.example.com", 5061)
rescue Errno::ECONNRESET => e
  tcp.close_connection("proxy.example.com", 5061)  # Clear from pool
  # Retry or handle error
end
```

### TCP: Partial Reads and Buffering

If the socket receives partial messages, the `receive_message` loop buffers automatically until a complete message (headers + Content-Length body) is available. No special handling is required.

### WebSocket: Async-WebSocket Not Available

```ruby
require "rsip/agent"
ws = RSIP::Transport::WebSocket.new("wss://sip.example.com:8443")
ws.send_message(message)
# => LoadError: async-websocket client support is unavailable
```

**Solution**: Install the async-websocket gem:

```bash
bundle add async-websocket
```

## Performance Notes

- **UDP**: Suitable for low-latency messaging (<1300 bytes). No connection setup overhead.
- **TCP**: Suitable for large messages and reliable delivery. Connection setup and teardown overhead amortized across multiple messages via pooling.
- **WebSocket**: Suitable for browser-based SIP (WebRTC). Adds frame overhead, but benefits from HTTP proxies and firewalls that allow port 443.

Default MTU threshold (1300 bytes) is tuned for SIP compatibility across NAT.

## Testing

Transport behaviors are tested end-to-end using a mock SIP server fixture:

```bash
bundle exec rspec spec/lib/rsip/transport/integration_spec.rb
```

For unit tests of individual transports:

```bash
bundle exec rspec spec/lib/rsip/transport/udp_spec.rb
bundle exec rspec spec/lib/rsip/transport/tcp_spec.rb
bundle exec rspec spec/lib/rsip/transport/websocket_spec.rb
bundle exec rspec spec/lib/rsip/transport/manager_spec.rb
```

## API Reference

See [YARD Documentation](yard/) for full method signatures and examples. Key classes:

- `RSIP::Transport::Manager` -- Orchestrator for transport selection and message dispatch
- `RSIP::Transport::UDP` -- Datagram transport
- `RSIP::Transport::TCP` -- Stream transport with pooling
- `RSIP::Transport::WebSocket` -- WebSocket transport

## See Also

- [agent.md](agent.md) -- agent tier lifecycle, callbacks, and YAML configuration
- [security.md](security.md) -- agent tier security model and production recommendations
- [architecture_blueprint.md](architecture_blueprint.md) -- full gem architecture reference
- `RSIP::Message.parse` -- Parse incoming SIP data
- `RSIP::Proxy::ViaHelper` -- Via header manipulation
- `RSIP::Message::Resolver` -- RFC 3263 DNS-based server location
- `RSIP::Transaction::Layer` -- State machine routing for matched transactions
