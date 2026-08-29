module RSIP
  module Transport
    # WebSocket (WSS) transport for SIP over secure WebSocket.
    #
    # Implements RFC 7118 (SIP over WebSocket) with one frame = one SIP message semantics.
    # The WebSocket client factory is injectable for testability; by default, uses the
    # async-websocket gem (available only with Ruby 3.3+).
    #
    # Each send writes one complete SIP message as a single frame. Each receive reads
    # one frame and returns it as a complete message string. Reconnection happens
    # automatically on close.
    #
    # @example Creating a WebSocket transport
    #   ws = RSIP::Transport::WebSocket.new("wss://sip.example.com:8443")
    #
    # @example Sending a message
    #   message = "INVITE sip:alice@example.com SIP/2.0\r\n...\r\n"
    #   ws.send_message(message)
    #
    # @example Receiving a message loop
    #   ws.connect("wss://sip.example.com:8443")
    #   loop do
    #     msg = ws.receive_message
    #     break if msg.nil?
    #     parsed = RSIP::Message.parse(msg)
    #     puts "Received #{parsed.class}"
    #   close
    #
    # @see RSIP::Transport::Manager for automatic transport selection and routing
    class WebSocket
      # @return [String] the WebSocket URL (wss://hostname:port)
      attr_reader :url

      # @return [Symbol] current connection state (+:disconnected+, +:connecting+,
      #   +:open+, +:closed+, +:failed+)
      attr_reader :connection_state

      # Initialize a WebSocket transport.
      #
      # @param url [String] the WebSocket URL (e.g., "wss://sip.example.com:8443")
      # @param options [Hash] initialization options
      # @option options [Proc] :client_factory callable that accepts (url) and returns
      #   a WebSocket client object (default uses async-websocket)
      def initialize(url = nil, options = {})
        options = (options || {}).with_indifferent_access
        @url = url
        @client_factory = options[:client_factory]
        @client = nil
        @connection_state = :disconnected
      end

      # States through which the connection transitions.
      # RFC 7118: WebSocket connection lifecycle for SIP transport.
      # @return [Array<Symbol>]
      STATES = %i[disconnected connecting open closed failed].freeze

      # Returns true when the connection is in the +:open+ state.
      # @return [Boolean]
      def connected?
        @connection_state == :open
      end

      # Returns true when the connection is in the +:disconnected+ state.
      # @return [Boolean]
      def disconnected?
        @connection_state == :disconnected
      end

      # Returns true when the connection is in the +:failed+ state.
      # @return [Boolean]
      def failed?
        @connection_state == :failed
      end

      # Establish or ensure a WebSocket connection.
      #
      # If already connected, returns the existing client. Otherwise, calls the
      # client factory and establishes a new connection.
      #
      # @param reconnect_url [String] the WebSocket URL (overrides default url if provided)
      # @return [Object] the WebSocket client object
      # @raise [ArgumentError] if no URL is provided (neither via constructor nor here)
      # @raise [LoadError] if async-websocket gem is not available
      def connect(reconnect_url = nil)
        target_url = reconnect_url || @url
        raise ArgumentError, "WebSocket URL is required" if target_url.nil? || target_url.to_s.empty?

        if @client && connected?
          return @client
        end

        @connection_state = :connecting

        begin
          @client = client_factory.call(target_url)
          @connection_state = :open
        rescue StandardError => e
          @connection_state = :failed
          raise e
        end

        @client
      end

      # Send a message over the WebSocket connection.
      #
      # Connects if not already connected, then writes the message as a single frame.
      #
      # @param message [String, #to_s] the complete SIP message
      # @return [void]
      # @raise [LoadError] if async-websocket is unavailable
      def send_message(message)
        connect
        @client.write(message.to_s)
      end

      # Receive a message (one frame) from the WebSocket connection.
      #
      # Connects if not already connected, then reads one frame. Returns nil if
      # the frame is nil (which may indicate EOF or connection closure).
      #
      # @return [String, nil] the message frame as a string, or nil if frame is nil
      def receive_message
        connect
        frame = @client.read
        frame.nil? ? nil : frame.to_s
      end

      # Close the WebSocket connection and transition to +:closed+.
      #
      # After closing, the next send/receive will re-establish the connection.
      def close
        return unless @client

        @client.close if @client.respond_to?(:close)
        @client = nil
        @connection_state = :closed
      end

      # Marks the connection as failed externally (e.g. when a read returns nil
      # indicating EOF).  Transitions to +:failed+ without closing the client.
      #
      # @return [self]
      def mark_failed
        @connection_state = :failed
        self
      end

      private

      # Get or initialize the WebSocket client factory.
      #
      # Default returns a lambda that uses async-websocket's synchronous Client.connect.
      # Can be overridden via the :client_factory option in the constructor for testing.
      #
      # @return [Proc] callable that accepts (url) and returns a WebSocket client
      # @raise [LoadError] if async-websocket is not available in the default factory
      def client_factory
        @client_factory ||= lambda do |target_url|
          begin
            require "async/websocket/client"
          rescue LoadError
            raise LoadError, "async-websocket client support is unavailable"
          end

          Async::WebSocket::Client.connect(URI.parse(target_url))
        end
      end
    end
  end
end
