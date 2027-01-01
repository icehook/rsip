module RSIP
  module Transport
    # UDP datagram transport.
    #
    # Implements RFC 3261 Section 18.1.1 (UDP) with a configurable MTU (Maximum Transmission Unit).
    # All datagrams larger than the MTU are rejected with MessageTooLargeError.
    # The UDP socket is lazily bound on first use.
    #
    # When using UDP for SIP, keep datagrams under 1300 bytes to ensure compatibility across NAT
    # and firewalls. Messages exceeding the MTU should be resent via TCP.
    #
    # @example Creating a UDP transport
    #   udp = RSIP::Transport::UDP.new("192.168.1.10", 5060, :mtu => 1300)
    #   local = udp.local_address
    #   # => {:host => "192.168.1.10", :port => 5060}
    #
    # @example Sending a datagram
    #   message = "INVITE sip:alice@example.com SIP/2.0\r\n...\r\n"
    #   begin
    #     udp.send_datagram(message, "proxy.example.com", 5060)
    #   rescue UDP::MessageTooLargeError => e
    #     # Switch to TCP and retry
    #     puts "UDP payload too large: #{e.message}, retrying with TCP"
    #   end
    #
    # @example Receiving datagrams
    #   loop do
    #     result = udp.receive_datagram(65535)
    #     data = result[:data]
    #     host = result[:host]
    #     port = result[:port]
    #     message = RSIP::Message.parse(data)
    #     puts "Received #{message.class} from #{host}:#{port}"
    #   end
    class UDP
      # Raised when a UDP datagram exceeds the configured MTU.
      class MessageTooLargeError < StandardError; end

      # Default MTU in bytes. RFC 3261 recommends 1300 bytes to avoid fragmentation
      # across typical NAT and firewall configurations.
      DEFAULT_MTU = 1300

      # @return [String] the host address this UDP socket is bound to
      attr_reader :bind_host
      # @return [Integer] the port this UDP socket is bound to
      attr_reader :bind_port
      # @return [Integer] maximum datagram size in bytes
      attr_reader :mtu

      # Initialize a UDP transport.
      #
      # @param bind_host [String] host address to bind to (default "0.0.0.0" for wildcard)
      # @param bind_port [Integer] port to bind to (default 0 for ephemeral port)
      # @param options [Hash] additional options
      # @option options [Integer] :mtu maximum datagram size in bytes (default 1300)
      def initialize(bind_host = nil, bind_port = nil, options = {})
        options = (options || {}).with_indifferent_access
        @bind_host = bind_host || "0.0.0.0"
        @bind_port = bind_port || 0
        @mtu = options[:mtu] || DEFAULT_MTU
        @socket = nil
      end

      # Send a datagram to a remote address.
      #
      # Validates that the payload does not exceed the configured MTU before transmission.
      # If the payload is too large, raises MessageTooLargeError; the caller should retry
      # via TCP instead.
      #
      # @param payload [String, #to_s] the SIP message bytes to send
      # @param host [String] destination hostname or IP address
      # @param port [Integer] destination port
      # @return [Integer] number of bytes sent
      # @raise [MessageTooLargeError] if payload bytesize exceeds MTU
      def send_datagram(payload, host, port)
        data = payload.to_s
        if data.bytesize > @mtu
          raise MessageTooLargeError, "UDP payload exceeds MTU (#{data.bytesize} > #{@mtu})"
        end

        socket.send(data, 0, host, port)
      end

      # Receive a datagram from any remote address.
      #
      # Blocks until a datagram is available. Returns the received data and the
      # address of the sender.
      #
      # @param max_bytes [Integer] maximum number of bytes to receive in one call (default 65535)
      # @return [Hash] received datagram with keys :data (String), :host (String), :port (Integer)
      # @example
      #   data = udp.receive_datagram(4096)
      #   message = RSIP::Message.parse(data[:data])
      #   puts "From #{data[:host]}:#{data[:port]}"
      def receive_datagram(max_bytes = 65535)
        data, remote = socket.recvfrom(max_bytes)
        {
          :data => data,
          :host => remote[3],
          :port => remote[1]
        }
      end

      # Get the local address of the UDP socket.
      #
      # Useful for populating the sent-by parameter in Via headers or for
      # binding client transactions.
      #
      # @return [Hash] local address with keys :host (String) and :port (Integer)
      # @example
      #   local = udp.local_address
      #   puts "Listening on #{local[:host]}:#{local[:port]}"
      def local_address
        local = socket.addr
        {
          :host => local[3],
          :port => local[1]
        }
      end

      # Close the UDP socket and clean up resources.
      #
      # After closing, the next send/receive re-opens the socket on the same
      # bind address. Safe to call multiple times.
      #
      # @return [void]
      def close
        socket, @socket = @socket, nil
        socket.close if socket && !socket.closed?
      end

      private

      def socket
        @socket ||= begin
          require "socket"
          s = UDPSocket.new
          s.bind(@bind_host, @bind_port)
          s
        end
      end
    end
  end
end
