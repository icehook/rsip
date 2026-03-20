module RSIP
  # Transport layer for SIP message transmission via UDP, TCP, and WebSocket.
  #
  # Implements RFC 3261 Section 18 (Transport) and RFC 3263 (Location SIP Servers via DNS).
  # The Transport module provides pluggable transports with automatic selection based on
  # message size and explicit override. All transports handle message framing, connection
  # pooling (for TCP/WSS), and Via header stamping via Proxy::ViaHelper.
  #
  # @example Basic usage with Manager orchestrator
  #   udp = RSIP::Transport::UDP.new("0.0.0.0", 5060, :mtu => 1300)
  #   tcp = RSIP::Transport::TCP.new
  #   manager = RSIP::Transport::Manager.new(
  #     { :udp => udp, :tcp => tcp },
  #     :sent_by => "my-host:5060",
  #     :max_udp_bytes => 1300
  #   )
  #   request = RSIP::Message.parse(sip_string)
  #   result = manager.send_request(request, :host => "proxy.example.com", :port => 5060)
  #
  # @example Receiving inbound messages
  #   data, (_, port, host) = udp_socket.recvfrom(65535)
  #   result = manager.receive_inbound(data, :source_host => host, :source_port => port)
  #   response = result[:message]
  #   transaction = result[:transaction]
  #
  # @see RSIP::Transport::UDP UDP datagram transport with MTU guard
  # @see RSIP::Transport::TCP TCP stream transport with connection pooling
  # @see RSIP::Transport::WebSocket WebSocket transport for WSS endpoints
  # @see RSIP::Transport::Manager Orchestrator for transport selection and dispatch
  module Transport
  end
end
