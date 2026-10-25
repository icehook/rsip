module RSIP
  module Transport
    # TCP stream transport with connection pooling and message framing.
    #
    # Implements RFC 3261 Section 18.1.2 (TCP) with Content-Length based message framing.
    # Maintains a pool of persistent connections per (host, port) tuple. Each socket has
    # a per-socket buffer to accumulate partial reads until a complete message can be
    # extracted (via Content-Length header).
    #
    # A SIP message on TCP is framed as follows:
    #   1. Header lines: field-name: field-value\r\n (terminated by \r\n\r\n)
    #   2. Content-Length: N\r\n (must appear in headers)
    #   3. Body: N bytes of raw data
    #
    # The TCP class extracts complete messages from the accumulated buffer using these rules.
    # If the socket reaches EOF before a complete message is available, nil is returned.
    #
    # @example Creating a TCP transport
    #   tcp = RSIP::Transport::TCP.new(:read_size => 4096)
    #
    # @example Sending a message over TCP
    #   message = "INVITE sip:bob@example.com SIP/2.0\r\nContent-Length: 0\r\n\r\n"
    #   tcp.send_message(message, "proxy.example.com", 5061)
    #
    # @example Receiving a message
    #   socket = tcp.connect("proxy.example.com", 5061)
    #   loop do
    #     msg = tcp.receive_message(socket)
    #     break if msg.nil?  # EOF
    #     parsed = RSIP::Message.parse(msg)
    #     puts "Received: #{parsed.class}"
    #   end
    #
    # @see RSIP::Transport::Manager for automatic transport selection and routing
    class TCP
      # Default buffer size for TCP readpartial. Tuned for SIP message throughput.
      DEFAULT_READ_SIZE = 4096

      # Maximum bytes buffered per socket while waiting for a complete message.
      # RFC 3261 Section 18.1.2: a peer that never completes a
      # Content-Length-framed message would otherwise grow this buffer
      # without bound (memory-exhaustion vector).  When the cap is exceeded
      # without a complete frame, the connection is treated as a framing
      # violation: a RSIP::SIPError is raised so callers can close the
      # socket.  The buffer is left in place for inspection; pipelined
      # valid frames that merely exceed the cap together with a huge body
      # still frame correctly because extraction happens before the cap check.
      MAX_BUFFER_SIZE = 1_048_576

      # Initialize a TCP transport.
      #
      # @param options [Hash] initialization options
      # @option options [Integer] :read_size buffer size for readpartial (default 4096)
      # @option options [Proc] :connector callable that accepts (host, port) and returns a socket
      #   (default creates TCPSocket via internal _build_socket)
      def initialize(options = {})
        options = (options || {}).with_indifferent_access
        @read_size = options[:read_size] || DEFAULT_READ_SIZE
        @connector = options[:connector] || lambda { |host, port| _build_socket(host, port) }
        @connections = {}
        @buffers = {}
      end

      # Establish or retrieve a persistent TCP connection to (host, port).
      #
      # If a connection already exists for this (host, port) pair and is still open,
      # returns the cached socket. Otherwise, creates a new connection, caches it,
      # and returns it. Useful for manual connection management or multiplexed send/receive.
      #
      # @param host [String] remote hostname or IP address
      # @param port [Integer] remote port
      # @return [Socket] a TCPSocket (or compatible socket object from custom connector)
      # @example
      #   socket = tcp.connect("proxy.example.com", 5061)
      #   tcp.send_message("...", "proxy.example.com", 5061)  # Reuses above socket
      def connect(host, port)
        key = _connection_key(host, port)
        existing = @connections[key]
        if existing
          if existing.respond_to?(:closed?)
            return existing unless existing.closed?
          else
            return existing
          end
        end

        socket = @connector.call(host, port)
        @connections[key] = socket
        @buffers[socket.object_id] ||= ""
        socket
      end

      # Send a message over a TCP connection.
      #
      # Creates or reuses a connection to the specified (host, port). The message must be
      # a complete SIP message with Content-Length header and CRLF line endings.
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

      # Receive a complete SIP message from a TCP socket.
      #
      # Accumulates data in an internal per-socket buffer until a complete message
      # (header terminator \r\n\r\n + Content-Length body) is available. Blocks on
      # readpartial until data arrives or socket reaches EOF.
      #
      # Returns nil if EOF is reached before a complete message is available.
      #
      # @param socket [Socket] a TCPSocket or compatible readable/writable object
      # @return [String, nil] the complete message (headers + body), or nil on EOF
      # @example
      #   socket = tcp.connect("proxy.example.com", 5061)
      #   while msg = tcp.receive_message(socket)
      #     parsed = RSIP::Message.parse(msg)
      #     handle(parsed)
      #   end
      #   tcp.close_connection("proxy.example.com", 5061)
      def receive_message(socket)
        _buffer_for(socket)

        loop do
          parsed = _extract_one_message(socket)
          return parsed if parsed

          begin
            chunk = socket.readpartial(@read_size)
            buffer = _buffer_for(socket) << chunk
            # Re-attempt extraction first: pipelined frames that together
            # exceed the cap are still frameable message-by-message.
            parsed = _extract_one_message(socket)
            return parsed if parsed

            # No complete frame yet and the buffer is over the cap: the peer
            # is either flooding without valid framing or declaring a body
            # larger than the cap.  Raise so the caller can close the socket
            # rather than silently discarding data or leaking memory.
            if buffer.bytesize > MAX_BUFFER_SIZE
              raise RSIP::SIPError,
                    "TCP message framing exceeded #{MAX_BUFFER_SIZE} bytes " \
                    "without a complete frame"
            end
          rescue EOFError
            # EOF with no complete frame available means no more messages.
            return _extract_one_message(socket)
          end
        end
      end

      # Close a specific connection.
      #
      # Closes the socket for (host, port) and removes it from the connection pool.
      # The next send/receive to the same host:port will establish a new connection.
      #
      # @param host [String] remote hostname or IP address
      # @param port [Integer] remote port
      def close_connection(host, port)
        key = _connection_key(host, port)
        socket = @connections.delete(key)
        return unless socket

        @buffers.delete(socket.object_id)
        socket.close unless socket.closed?
      end

      # Close all cached connections and clean up resources.
      #
      # Called during shutdown or when the TCP transport is no longer needed.
      def close_all
        @connections.each_value do |socket|
          socket.close unless socket.closed?
        end
        @connections.clear
        @buffers.clear
      end

      private

      private

      def _build_socket(host, port)
        require "socket"
        TCPSocket.new(host, port)
      end

      def _connection_key(host, port)
        "#{host}:#{port}"
      end

      def _buffer_for(socket)
        @buffers[socket.object_id] ||= ""
      end

      def _extract_one_message(socket)
        buffer = _buffer_for(socket)
        header_end = buffer.index("\r\n\r\n")
        return nil unless header_end

        headers = buffer[0...header_end]
        m = headers.match(/\A(?:.|\r|\n)*?\r\nContent-Length:\s*(\d+)\b/im)
        content_length = m ? m[1].to_i : 0

        total_size = header_end + 4 + content_length
        return nil if buffer.bytesize < total_size

        message = buffer.byteslice(0, total_size)
        remaining = buffer.byteslice(total_size..-1)
        @buffers[socket.object_id] = remaining ? remaining : ""
        message
      end

      # Extract one complete SIP message from the socket buffer.
      #
      # A SIP message consists of headers (terminated by \\r\\n\\r\\n) followed by
      # Content-Length bytes of body. Returns the headers + body as a single string,
      # or nil if not enough data has been accumulated yet.
      #
      # @param socket [Socket] the TCPSocket from which to extract
      # @return [String, nil] the complete message, or nil if incomplete
      def _extract_one_message(socket)
        buffer = _buffer_for(socket)
        header_end = buffer.index("\r\n\r\n")
        return nil unless header_end

        headers = buffer[0...header_end]
        m = headers.match(/\A(?:.|\r|\n)*?\r\nContent-Length:\s*(\d+)\b/im)
        content_length = m ? m[1].to_i : 0

        total_size = header_end + 4 + content_length
        return nil if buffer.bytesize < total_size

        message = buffer.byteslice(0, total_size)
        remaining = buffer.byteslice(total_size..-1)
        @buffers[socket.object_id] = remaining ? remaining : ""
        message
      end

      # Get or initialize the buffer for a socket.
      #
      # @param socket [Socket] the socket
      # @return [String] mutable buffer for accumulating partial reads
      def _buffer_for(socket)
        @buffers[socket.object_id] ||= ""
      end

      # Generate a connection pool key from host and port.
      #
      # @param host [String] hostname or IP
      # @param port [Integer] port number
      # @return [String] the pool key (host:port)
      def _connection_key(host, port)
        "#{host}:#{port}"
      end

      # Build a new TCPSocket and connect it.
      #
      # @param host [String] hostname or IP
      # @param port [Integer] port number
      # @return [Socket] a newly connected TCPSocket
      def _build_socket(host, port)
        require "socket"
        TCPSocket.new(host, port)
      end
    end
  end
end
