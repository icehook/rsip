# RSIP Transport Layer

This how-to guide covers optional SIP transports: UDP, TCP, TLS, SCTP, and WebSocket.
For the implemented portions of RFC 3261 Section 18, RFC 4168, RFC 7118, and RFC 3263, see
the [RFC index](rfc_index.md).

The combined `require "rsip/agent"` entry point requires Ruby >= 3.3 and async dependencies.
The core `require "rsip"` does not load transports. The stdlib socket classes can be required
individually without loading the agent runtime, as shown below.

## Overview

The Transport layer provides:

- **UDP**: Datagram transport with MTU (Maximum Transmission Unit) guard
- **TCP**: Stream transport with connection pooling and Content-Length framing
- **TLS**: TCP subclass that wraps each socket in OpenSSL, inheriting pooling and framing
- **SCTP**: `SOCK_SEQPACKET` transport with message boundaries, so no Content-Length framing is
needed
- **WebSocket**: WSS (WebSocket Secure) transport via async-websocket
- **Manager**: Orchestrator for automatic transport selection, Via stamping, and message dispatch

### What gets loaded

`require "rsip/agent"` loads `Manager`, `UDP`, `TCP`, and `WebSocket`. **`TLS` and `SCTP` are not
loaded by it.** Require them explicitly:

```ruby
require "rsip"
require "rsip/agent"
require "rsip/transport/tls"     # subclasses TCP, so rsip/transport/tcp must be loaded first
require "rsip/transport/sctp"
```

Loading classes does not start listeners or drive an agent sender. The application creates
transports, receives socket data, schedules transaction timers, and closes resources.

Both implement the same `send_message` / `receive_message` / `close_connection` / `close_all`
interface as `TCP`, so they can be handed to `Manager` alongside the others once required.

Only `RSIP::Transport::WebSocket` genuinely needs the async gems. UDP, TCP, TLS, SCTP, and
Manager are plain Ruby over stdlib sockets, so they can also be loaded without the agent tier
and without `async` installed at all:

```ruby
require "rsip"
require "rsip/transport"
require "rsip/transport/udp"
require "rsip/transport/tcp"
require "rsip/transport/manager"
require "rsip/transport/tls"     # optional
require "rsip/transport/sctp"    # optional
```

## Basic Usage

### Setting Up a Manager

```ruby
require "rsip"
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
# Receive a datagram; receive_datagram returns the payload and the sender's address
datagram = udp.receive_datagram(65535)

# Process the message
result = manager.receive_inbound(datagram[:data], :source_host => datagram[:host], :source_port => datagram[:port])
message = result[:message]
transaction = result[:transaction]

case message
when RSIP::Message::SIPRequest
  puts "Received request: #{message.method} to #{message.request_uri}"
when RSIP::Message::SIPResponse
  puts "Received response: #{message.status_code} #{message.reason}"
end
```

### Transport Selection

Selection order is the Request-URI `transport` parameter, then the `:transport` option, then the
message size. `sips:` requests are secure only:

```ruby
# Small message (<= max_udp_bytes) uses UDP
small_invite = RSIP::Message.parse("INVITE sip:alice@example.com SIP/2.0\r\nContent-Length: 0\r\n\r\n")
transport = manager.select_transport(small_invite)  # => :udp

# Explicit override
transport = manager.select_transport(invite, :transport => :tcp)  # => :tcp (forced)

# A sips: target defaults to TLS and never falls back to a cleartext transport
secure = RSIP::Message.parse("INVITE sips:alice@example.com SIP/2.0\r\nContent-Length: 0\r\n\r\n")
manager.select_transport(secure)                       # => :tls
manager.select_transport(secure, :transport => :udp)   # raises RSIP::SIPError
```

A selection whose transport is not registered raises `RSIP::SIPError` before anything is sent. The
default port is 5061 for TLS and 443 for WSS when the URI names none.

## RFC Compliance

### RFC 3261 - SIP: Session Initiation Protocol

- **Section 8.1.1.1** (Via Header): The Manager automatically stamps the Via header with sent-by
  address and branch parameter using `Proxy::ViaHelper.add_via`.
- **Section 18.1.1** (UDP): The UDP class implements datagram transmission with MTU guard (1300
  bytes default).
- **Section 18.1.2** (TCP): The TCP class implements persistent, framed messaging via
Content-Length, including the compact `l` form, counted in bytes rather than characters. The TLS
class inherits that behavior over an OpenSSL socket.

### RFC 4168 - SCTP as a Transport for SIP

The SCTP class uses `SOCK_SEQPACKET` sockets, which preserve message boundaries: one send is one SIP
message, one receive is one complete SIP message, and Content-Length framing is not consulted.
`_build_socket` raises `SocketError` with a descriptive message when the kernel has no SCTP support,
so callers can fall back to TCP.

### RFC 3263 - Locating SIP Servers via DNS

The Manager uses message size as a transport selection heuristic: messages larger than
`max_udp_bytes` use TCP. For full RFC 3263 (NAPTR/SRV) support, use `RSIP::Message::Resolver` (in
the core tier).

### RFC 3581 - An Extension to SIP for Symmetric Response Routing

The Manager automatically normalizes inbound requests by adding `received` and `rport` parameters to
the top Via header. This enables the sender to detect and traverse NAT:

```text
# Before receive_inbound
Via: SIP/2.0/UDP proxy.example.com:5060;branch=z9hG4bK776asdhds

# After receive_inbound with source_host="203.0.113.5", source_port=62345
Via: SIP/2.0/UDP proxy.example.com:5060;branch=z9hG4bK776asdhds;received=203.0.113.5;rport=62345
```

### RFC 7118 - The WebSocket Protocol as a Transport for the Session Initiation Protocol (SIP)

The WebSocket class implements one-frame-per-message semantics: each `write` sends one SIP message
as a single frame, and each `read` receives one frame as a complete message.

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

TCP detects complete messages using the `Content-Length` header, in its long or compact `l` form.
Partial reads are buffered per-socket automatically.

The frame length comes from `RSIP::Message::Framing.declared_content_length`, the same rule a
strict parse applies, so a stream split and a validated message cannot disagree. It reads logical
header fields, so a length that a folded continuation line completes (`l:` followed by ` 12`) is
honoured and a continuation of another field is never mistaken for one (RFC 3261 Section 7.3.1).
A message that repeats `Content-Length` with two different values declares no length at all; the
framer raises `RSIP::SIPError` rather than choosing one, because the next frame boundary would
otherwise depend on which value the peer's parser used (RFC 3261 Section 7.4.2).

### TLS

`RSIP::Transport::TLS` is a `TCP` subclass. It inherits the connection pool, the Content-Length
framing, and the per-socket read buffer, and overrides only how a socket is built: a `TCPSocket`
wrapped in an `OpenSSL::SSL::SSLSocket`, with SNI set from the host and `post_connection_check` run
after the handshake.

```ruby
require "rsip/transport/tls"

# Default context: VERIFY_PEER against the system trust store.
tls = RSIP::Transport::TLS.new
tls.send_message(raw_sip_string, "proxy.example.com", 5061)
```

Supply your own context for a private CA or a client certificate. A supplied context is used
as-is, so enable peer verification explicitly:

```ruby
ctx = OpenSSL::SSL::SSLContext.new
ctx.verify_mode = OpenSSL::SSL::VERIFY_PEER
ctx.cert     = OpenSSL::X509::Certificate.new(File.read("client.crt"))
ctx.key      = OpenSSL::PKey::RSA.new(File.read("client.key"))
ctx.ca_file  = "ca-bundle.pem"

tls = RSIP::Transport::TLS.new(:ssl_context => ctx)
```

```ruby
# Testing only. VERIFY_NONE accepts any certificate, including an attacker's.
ctx = OpenSSL::SSL::SSLContext.new
ctx.verify_mode = OpenSSL::SSL::VERIFY_NONE
tls = RSIP::Transport::TLS.new(:ssl_context => ctx)
```

A `:connector` lambda replaces socket construction entirely and therefore skips SSL wrapping. Use it
for test doubles, not to disable TLS in production.

Everything else on the class is TCP's: `close_connection(host, port)`, `close_all`, and
`receive_message(socket)`.

### SCTP

`RSIP::Transport::SCTP` keeps its own pool keyed by `(host, port)` and matches the TCP interface,
but it is not a TCP subclass: message boundaries come from the socket, not from Content-Length.

```ruby
require "rsip/transport/sctp"

sctp = RSIP::Transport::SCTP.new(:read_size => 65535)

socket = sctp.connect("proxy.example.com", 5060)
sctp.send_message(raw_sip_string, "proxy.example.com", 5060)
raw = sctp.receive_message(socket)   # one complete SIP message

sctp.close_connection("proxy.example.com", 5060)
sctp.close_all
```

Detect a kernel without SCTP and fall back:

```ruby
begin
  sctp.connect("proxy.example.com", 5060)
rescue SocketError => e
  warn "SCTP unavailable: #{e.message}"
  tcp.send_message(raw_sip_string, "proxy.example.com", 5060)
end
```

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

`connect` replaces a cached socket when `closed?` reports that it is closed. A peer reset may
still appear only when a read or write fails. Remove that connection from the pool before
deciding whether the SIP operation can be retried:

```ruby
begin
  tcp.send_message(message, "proxy.example.com", 5061)
rescue Errno::ECONNRESET => e
  tcp.close_connection("proxy.example.com", 5061)  # Clear from pool
  # Retry or handle error
end
```

### TCP: Partial Reads and Buffering

If the socket receives partial messages, the `receive_message` loop buffers automatically until a
complete message (headers + Content-Length body) is available. No special handling is required.

Incomplete buffered frames are capped by `TCP::MAX_BUFFER_SIZE` (1 MiB). A framing overflow
raises `RSIP::SIPError`; close that connection. The guard is not a global memory or connection
limit. The application must also handle end-of-stream and malformed Content-Length errors.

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
- **TCP**: Suitable for large messages and reliable delivery. Connection setup and teardown overhead
  amortized across multiple messages via pooling.
- **TLS**: TCP's cost plus a handshake per new connection. Pooling makes that a per-peer cost, not a
per-message one. The default port is 5061.
- **SCTP**: No Content-Length scan on receive, since the socket delivers whole messages. Requires
kernel SCTP support, which many hosts and most container images lack.
- **WebSocket**: Suitable for browser-based SIP (WebRTC). Adds frame overhead, but benefits from
  HTTP proxies and firewalls that allow port 443.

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
bundle exec rspec spec/lib/rsip/transport/tls_spec.rb
bundle exec rspec spec/lib/rsip/transport/sctp_spec.rb
bundle exec rspec spec/lib/rsip/transport/websocket_spec.rb
bundle exec rspec spec/lib/rsip/transport/manager_spec.rb
```

## API Reference

Run `yard doc` for full method signatures and examples. Key classes:

- `RSIP::Transport::Manager`, orchestrator for transport selection and message dispatch
- `RSIP::Transport::UDP`, datagram transport with an MTU guard
- `RSIP::Transport::TCP`, stream transport with pooling and Content-Length framing
- `RSIP::Transport::TLS`, TCP over OpenSSL (require `rsip/transport/tls`)
- `RSIP::Transport::SCTP`, SEQPACKET transport (require `rsip/transport/sctp`)
- `RSIP::Transport::WebSocket`, WebSocket transport with a connection state machine

## See Also

- [agent.md](agent.md) for agent tier lifecycle, callbacks, and YAML configuration
- [security.md](security.md) for the agent tier threat model and production recommendations
- [rfc_index.md](rfc_index.md) for the status of RFC 3261 Section 18, 3263, 4168, and 7118
- [architecture_blueprint.md](architecture_blueprint.md) for the full gem architecture reference
- `RSIP::Message.parse` parses incoming SIP data
- `RSIP::Proxy::ViaHelper` manipulates Via headers
- `RSIP::Message::Resolver` performs RFC 3263 DNS-based server location
- `RSIP::Transaction::Layer` routes matched transactions to their state machines
