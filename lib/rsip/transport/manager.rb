module RSIP
  module Transport
    # Orchestrator for transport selection, Via stamping, and inbound message dispatch.
    #
    # The Manager handles three key responsibilities:
    #
    # 1. **Transport Selection** (RFC 3263): Choose UDP or TCP based on message size.
    #    Messages smaller than max_udp_bytes use UDP; larger messages use TCP.
    #    Explicit :transport option overrides automatic selection.
    #
    # 2. **Via Header Stamping** (RFC 3261 Section 8.1.1.1): Prepends a Via header
    #    with the local sent_by address and auto-generated branch parameter before
    #    sending. Uses RSIP::Proxy::ViaHelper.add_via internally.
    #
    # 3. **Inbound Dispatch**: Routes received messages to the Transaction::Layer
    #    for client/server transaction matching. Normalizes inbound requests by
    #    adding received and rport parameters to the top Via (RFC 3581).
    #
    # @example Creating a Manager with UDP and TCP transports
    #   udp = RSIP::Transport::UDP.new("192.168.1.10", 5060)
    #   tcp = RSIP::Transport::TCP.new
    #   manager = RSIP::Transport::Manager.new(
    #     { :udp => udp, :tcp => tcp },
    #     :sent_by => "192.168.1.10:5060",
    #     :transaction_layer => txn_layer,
    #     :max_udp_bytes => 1300
    #   )
    #
    # @example Sending a request with automatic transport selection
    #   invite = RSIP::Message.parse(sip_invite_string)
    #   result = manager.send_request(invite)
    #   # result = {
    #   #   :transport => :udp,
    #   #   :request => stamped_request,
    #   #   :host => "proxy.example.com",
    #   #   :port => 5060
    #   # }
    #
    # @example Handling inbound messages
    #   raw_data = udp_socket.recvfrom(65535)[0]
    #   result = manager.receive_inbound(raw_data, :source_host => "...", :source_port => ...)
    #   message = result[:message]  # Parsed RSIP::Message
    #   transaction = result[:transaction]  # Matched client or server transaction
    #
    # @see RSIP::Transport::UDP
    # @see RSIP::Transport::TCP
    # @see RSIP::Transport::WebSocket
    # @see RSIP::Proxy::ViaHelper
    # @see RSIP::Transaction::Layer
    class Manager
      # @return [Hash] the configured transports, keyed by symbol (:udp, :tcp, :ws, :wss)
      attr_reader :transports
      # @return [Object] the transaction layer for matching inbound responses/requests
      attr_reader :transaction_layer
      # @return [Integer] threshold in bytes; messages larger than this use TCP
      attr_reader :max_udp_bytes
      # @return [String] local address (host:port) stamped into Via headers
      attr_reader :sent_by

      # Initialize a Transport Manager.
      #
      # @param transports [Hash] available transports, keyed by symbol. Example: {:udp => UDP.new, :tcp => TCP.new}
      # @param options [Hash] configuration
      # @option options [Object] :transaction_layer the transaction layer for matching inbound responses (optional)
      # @option options [Integer] :max_udp_bytes size threshold for UDP/TCP selection (default 1300)
      # @option options [String] :sent_by local address for Via stamping, e.g., "my-host:5060" (default "127.0.0.1:5060")
      def initialize(transports = {}, options = {})
        options = (options || {}).with_indifferent_access
        @transports = (transports || {}).with_indifferent_access
        @transaction_layer = options[:transaction_layer]
        @max_udp_bytes = options[:max_udp_bytes] || 1300
        @sent_by = options[:sent_by] || "127.0.0.1:5060"
      end

      # Select a transport for outbound transmission.
      #
      # If options[:transport] is set, uses that transport (e.g., :tcp to force TCP).
      # Otherwise selects based on message size: UDP if message fits within max_udp_bytes,
      # TCP otherwise (RFC 3263 fallback logic).
      #
      # @param request [RSIP::Message::SIPRequest] the request to route
      # @param options [Hash] routing options
      # @option options [Symbol] :transport explicit transport override (:udp, :tcp, :ws, :wss)
      # @return [Symbol] the selected transport key (:udp, :tcp, :ws, :wss)
      #
      # @example
      #   manager = Manager.new({:udp => ..., :tcp => ...}, :max_udp_bytes => 1300)
      #   invite = RSIP::Message.parse(sip_string)
      #   selected = manager.select_transport(invite)  # => :udp or :tcp
      #   selected = manager.select_transport(invite, :transport => :tcp)  # => :tcp (forced)
      def select_transport(request, options = {})
        options = (options || {}).with_indifferent_access
        explicit = options[:transport]
        return explicit.to_sym if explicit

        payload_size = request.to_sip_string.bytesize
        payload_size > @max_udp_bytes ? :tcp : :udp
      end

      # Send an outbound request with Via stamping.
      #
      # Performs three steps:
      # 1. Selects the transport via select_transport
      # 2. Stamps a Via header with sent_by and branch via RSIP::Proxy::ViaHelper.add_via
      # 3. Sends the stamped request via the chosen transport
      #
      # The returned hash includes the stamped request for logging/debugging.
      #
      # @param request [RSIP::Message::SIPRequest] the request to send
      # @param options [Hash] sending options
      # @option options [Symbol] :transport transport override
      # @option options [String] :host destination host (default from request URI)
      # @option options [Integer] :port destination port (default from request URI or 5060)
      # @return [Hash] result with keys:
      #   - :transport (Symbol) the transport used
      #   - :request (RSIP::Message::SIPRequest) the stamped request
      #   - :host (String) the destination host
      #   - :port (Integer) the destination port
      # @raise [RSIP::SIPError] if selected transport is not configured
      #
      # @example
      #   result = manager.send_request(invite, :host => "proxy.example.com", :port => 5060)
      #   puts "Sent via #{result[:transport]} to #{result[:host]}:#{result[:port]}"
      def send_request(request, options = {})
        options = (options || {}).with_indifferent_access
        selected = select_transport(request, options)
        transport = @transports[selected]
        raise RSIP::SIPError, "Transport not configured: #{selected}" unless transport

        stamped_request = RSIP::Proxy::ViaHelper.add_via(
          request,
          :sent_by => @sent_by,
          :transport => _via_transport_token(selected)
        )

        payload = stamped_request.to_sip_string
        host = options[:host] || stamped_request.request_uri.host
        port = options[:port] || stamped_request.request_uri.port || 5060

        if transport.respond_to?(:send_datagram)
          transport.send_datagram(payload, host, port)
        else
          transport.send_message(payload, host, port)
        end

        {
          :transport => selected,
          :request => stamped_request,
          :host => host,
          :port => port
        }
      end

      # Receive and process an inbound message.
      #
      # Parses raw incoming data (or accepts a pre-parsed Message) and attempts to
      # match it to a transaction via the transaction layer. For inbound requests,
      # normalizes the top Via header with received and rport parameters if source
      # host/port are provided (RFC 3581 NAT detection).
      #
      # @param data_or_message [String, RSIP::Message] raw SIP bytes or pre-parsed Message
      # @param options [Hash] receiving options
      # @option options [String] :source_host the source IP (for Via normalization in requests)
      # @option options [Integer] :source_port the source port (for Via normalization in requests)
      # @return [Hash] result with keys:
      #   - :message (RSIP::Message::SIPRequest or SIPResponse) the parsed/normalized message
      #   - :transaction (Object, nil) the matched client/server transaction, or nil if no match
      #
      # @example With received/rport normalization
      #   raw_invite = socket.recvfrom(65535)[0]
      #   result = manager.receive_inbound(raw_invite, :source_host => "10.0.0.5", :source_port => 62345)
      #   request = result[:message]  # Via has been normalized with received and rport
      def receive_inbound(data_or_message, options = {})
        options = (options || {}).with_indifferent_access
        message = data_or_message.is_a?(String) ? RSIP::Message.parse(data_or_message) : data_or_message

        if message.is_a?(RSIP::Message::SIPRequest) && options[:source_host] && options[:source_port]
          message = add_received_rport(message, options[:source_host], options[:source_port])
        end

        transaction = nil
        if message.is_a?(RSIP::Message::SIPResponse) && @transaction_layer && @transaction_layer.respond_to?(:match_client)
          transaction = @transaction_layer.match_client(message)
        elsif message.is_a?(RSIP::Message::SIPRequest) && @transaction_layer && @transaction_layer.respond_to?(:match_server)
          transaction = @transaction_layer.match_server(message)
        end

        {
          :message => message,
          :transaction => transaction
        }
      end

      # Add received and rport parameters to the top Via header of a request.
      #
      # Used internally by receive_inbound to normalize inbound requests per RFC 3581.
      # If the Via does not already have a received parameter, adds one with source_host.
      # Sets or replaces the rport parameter with source_port.
      #
      # Returns a new SIPRequest (immutable pattern).
      #
      # @param request [RSIP::Message::SIPRequest] the inbound request
      # @param source_host [String] the source IP address
      # @param source_port [Integer] the source port  
      # @return [RSIP::Message::SIPRequest] a new request with normalized top Via
      #
      # @example
      #   normalized = manager.add_received_rport(request, "203.0.113.5", 62345)
      #   # Top Via now has ;received=203.0.113.5;rport=62345
      def add_received_rport(request, source_host, source_port)
        top_via = request.headers_by_key("via").first
        return request unless top_via

        via_value = top_via.value.to_s.dup

        unless via_value =~ /;\s*received=/i
          via_value << ";received=#{source_host}"
        end

        if via_value =~ /;\s*rport(?:=[^;,\s]*)?/i
          via_value = via_value.gsub(/;\s*rport(?:=[^;,\s]*)?/i, ";rport=#{source_port}")
        else
          via_value << ";rport=#{source_port}"
        end

        replacement_via = RSIP::Message::Header.parse_line("Via: #{via_value}")

        replaced = false
        new_headers = request.headers.map do |header|
          if !replaced && header.is_a?(RSIP::Message::Header::ViaHeader)
            replaced = true
            replacement_via
          else
            header
          end
        end

        RSIP::Message::SIPRequest.build(
          request.method,
          request.heading[:uri],
          request.heading[:version] || "2.0",
          new_headers,
          request.body
        )
      end

      private

      # Map transport symbol to RFC 3261 Via protocol token.
      #
      # @param transport [Symbol] :udp, :tcp, :ws, :wss, or other
      # @return [String] uppercase protocol token for Via header
      def _via_transport_token(transport)
        case transport.to_sym
        when :udp
          "UDP"
        when :tcp
          "TCP"
        when :ws
          "WS"
        when :wss
          "WSS"
        else
          transport.to_s.upcase
        end
      end
    end
  end
end
