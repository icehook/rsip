module RSIP
  module Transport
    # SCTP transport for SIP over SEQPACKET sockets.
    #
    # Implements RFC 4168 (SCTP as a Transport for SIP) using SOCK_SEQPACKET
    # sockets, which preserve message boundaries without requiring Content-Length
    # based framing. Each send corresponds to one complete SCTP message; each
    # receive returns one complete message.
    #
    # Maintains a pool of persistent connections per (host, port) tuple, matching
    # the TCP transport's interface for pluggable use with Manager.
    #
    # If SCTP is not available on the system, _build_socket raises SocketError
    # with a descriptive message. Callers may override socket creation via the
    # +:connector+ option.
    #
    # @example Creating an SCTP transport
    #   sctp = RSIP::Transport::SCTP.new
    #
    # @example Sending a SIP message over SCTP
    #   message = "INVITE sip:bob@example.com SIP/2.0\r\nContent-Length: 0\r\n\r\n"
    #   sctp.send_message(message, "proxy.example.com", 5060)
    #
    # @example Handling unavailable SCTP
    #   begin
    #     socket = sctp.connect("proxy.example.com", 5060)
    #   rescue SocketError => e
    #     puts "SCTP unavailable: #{e.message}"
    #   end
    #
    # @see RSIP::Transport::TCP TCP transport with Content-Length framing
    # @see RSIP::Transport::Manager Transport selection and dispatch
    class SCTP
      # Default buffer size for SCTP recv. Large enough for any reasonable SIP message.
      DEFAULT_READ_SIZE = 65535

      # Initialize an SCTP transport.
      #
      # @param options [Hash] initialization options
      # @option options [Integer] :read_size buffer size for readpartial (default 65535)
      # @option options [Proc] :connector callable that accepts (host, port) and returns a socket
      #   (default creates Socket via _build_socket)
      def initialize(options = {})
        options = (options || {}).with_indifferent_access
        @read_size = options[:read_size] || DEFAULT_READ_SIZE
        @connector = options[:connector] || ->(host, port) { _build_socket(host, port) }
        @connections = {}
      end

      # Establish or retrieve a persistent SCTP connection to (host, port).
      #
      # If a connection already exists for this (host, port) pair and is still open,
      # returns the cached socket. Otherwise, creates a new connection, caches it,
      # and returns it.
      #
      # @param host [String] remote hostname or IP address
      # @param port [Integer] remote port
      # @return [Socket] a connected SCTP socket
      def connect(host, port)
        key = _connection_key(host, port)
        existing = @connections[key]
        if existing
          return existing unless existing.respond_to?(:closed?)
          return existing unless existing.closed?

        end

        socket = @connector.call(host, port)
        @connections[key] = socket
        socket
      end

      # Send a message over an SCTP connection.
      #
      # SCTP SEQPACKET preserves message boundaries, so the entire message arrives
      # as one unit on the receiving side.
      #
      # @param message [String, #to_s] the complete SIP message
      # @param host [String] remote hostname or IP address
      # @param port [Integer] remote port
      # @return [Socket] the socket used for transmission
      def send_message(message, host, port)
        socket = connect(host, port)
        socket.write(message.to_s)
        socket
      end

      # Receive a complete SIP message from an SCTP socket.
      #
      # SCTP SEQPACKET preserves message boundaries, so each readpartial call
      # returns one complete message. Returns nil on EOF.
      #
      # @param socket [Socket] a connected SCTP socket
      # @return [String, nil] the complete message, or nil on EOF
      def receive_message(socket)
        socket.readpartial(@read_size)
      rescue EOFError
        nil
      end

      # Close a specific SCTP connection.
      #
      # @param host [String] remote hostname or IP address
      # @param port [Integer] remote port
      def close_connection(host, port)
        key = _connection_key(host, port)
        socket = @connections.delete(key)
        return unless socket

        socket.close unless socket.closed?
      end

      # Close all cached SCTP connections and clean up resources.
      def close_all
        @connections.each_value do |socket|
          socket.close unless socket.closed?
        end
        @connections.clear
      end

      private

      # Build a new SCTP SEQPACKET socket and connect it.
      #
      # Uses IPPROTO_SCTP (132) for the protocol. If SCTP is not available on
      # the system, SocketError is rescued and re-raised with a descriptive message.
      #
      # @param host [String] hostname or IP
      # @param port [Integer] port number
      # @return [Socket] a newly connected SCTP socket
      def _build_socket(host, port)
        require "socket"
        socket = Socket.new(:INET, :SEQPACKET, 132)
        socket.connect(::Socket.pack_sockaddr_in(port, host))
        socket
      rescue SocketError => e
        raise SocketError, "SCTP not available: #{e.message}"
      end

      # Generate a connection pool key from host and port.
      def _connection_key(host, port)
        "#{host}:#{port}"
      end
    end
  end
end
