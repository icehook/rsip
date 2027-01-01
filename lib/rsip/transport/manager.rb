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

      # Default port per transport used when neither the Request-URI nor the
      # caller names one. RFC 3261 Section 26.2.2: SIPS/TLS uses 5061.
      # RFC 7118 Section 5: SIP over WebSocket uses the WSS default port.
      DEFAULT_PORTS = { :tls => 5061, :wss => 443 }.freeze
      # Default port for cleartext transports. RFC 3261 Section 19.1.2.
      DEFAULT_CLEARTEXT_PORT = 5060
      # Transports that keep SIP traffic confidential. A sips: Request-URI is
      # restricted to these (RFC 3261 Section 26.2.2).
      SECURE_TRANSPORTS = %i[tls wss].freeze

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
      # RFC 3261 Section 19.1: a sips: Request-URI requires TLS; the URI
      # transport parameter names the transport (RFC 3263 Section 4.1).
      # Selection order:
      #
      # 1. A sips: request routes over a secure transport only. A cleartext
      #    URI transport parameter or :transport option raises RSIP::SIPError.
      #    TLS is chosen when neither names a secure alternative (WSS allowed).
      # 2. Otherwise a transport named by the URI transport parameter, then
      #    the :transport option, wins.
      # 3. Otherwise message size decides: UDP if it fits within max_udp_bytes,
      #    TCP otherwise (RFC 3263 fallback logic).
      #
      # A selected transport that is not configured raises RSIP::SIPError before
      # anything is sent.
      #
      # @param request [RSIP::Message::SIPRequest] the request to route
      # @param options [Hash] routing options
      # @option options [Symbol] :transport explicit transport override (:udp, :tcp, :tls, :ws, :wss)
      # @return [Symbol] the selected transport key (:udp, :tcp, :tls, :ws, :wss)
      # @raise [RSIP::SIPError] if the target is secure-only and the transport is not,
      #   or if the selected transport is not configured
      #
      # @example
      #   manager = Manager.new({:udp => ..., :tcp => ...}, :max_udp_bytes => 1300)
      #   invite = RSIP::Message.parse(sip_string)
      #   selected = manager.select_transport(invite)  # => :udp or :tcp
      #   selected = manager.select_transport(invite, :transport => :tcp)  # => :tcp (forced)
      def select_transport(request, options = {})
        options = (options || {}).with_indifferent_access
        selected = _requested_transport(request, options)

        if _secure_request_uri?(request)
          cleartext = [_transport_from_uri(request), _normalize_transport(options[:transport])]
          refused = cleartext.compact.find { |transport| !SECURE_TRANSPORTS.include?(transport) }
          raise RSIP::SIPError, "sips: request requires a secure transport, got #{refused}" if refused

          selected ||= :tls
        end

        selected ||= request.to_sip_string.bytesize > @max_udp_bytes ? :tcp : :udp
        unless @transports.key?(selected.to_s)
          raise RSIP::SIPError, "Transport not configured: #{selected}"
        end

        selected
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
      # @option options [Integer] :port destination port (default from request URI, then
      #   the selected transport's default: 5061 for TLS, 443 for WSS, 5060 otherwise)
      # @return [Hash] result with keys:
      #   - :transport (Symbol) the transport used
      #   - :request (RSIP::Message::SIPRequest) the stamped request
      #   - :host (String) the destination host
      #   - :port (Integer) the destination port
      # @raise [RSIP::SIPError] if selected transport is not configured, if a sips:
      #   request would be sent in cleartext, or if the WSS transport is given a
      #   non-secure URL
      #
      # @example
      #   result = manager.send_request(invite, :host => "proxy.example.com", :port => 5060)
      #   puts "Sent via #{result[:transport]} to #{result[:host]}:#{result[:port]}"
      def send_request(request, options = {})
        options = (options || {}).with_indifferent_access
        selected = select_transport(request, options)
        transport = @transports[selected]

        stamped_request = RSIP::Proxy::ViaHelper.add_via(
          request,
          :sent_by => @sent_by,
          :transport => _via_transport_token(selected)
        )

        payload = stamped_request.to_sip_string
        # A WebSocket transport owns its endpoint; its URL is the routing target.
        endpoint = _websocket_endpoint(selected, transport)
        uri = stamped_request.request_uri
        host = options[:host] || (endpoint && endpoint.host) || uri.host
        port = options[:port] || (uri && uri.port) || (endpoint && endpoint.port) ||
               DEFAULT_PORTS[selected] || DEFAULT_CLEARTEXT_PORT

        if endpoint
          raise RSIP::SIPError, "wss transport requires a wss:// URL, got #{endpoint}" unless endpoint.scheme == "wss"

          transport.send_message(payload)
        elsif transport.respond_to?(:send_datagram)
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

      # Returns the transport named by the Request-URI, else the :transport option.
      #
      # RFC 3263 Section 4.1: the URI transport parameter takes precedence.
      #
      # @param request [RSIP::Message::SIPRequest] the request to route
      # @param options [Hash] routing options
      # @return [Symbol, nil] normalized transport symbol
      def _requested_transport(request, options)
        _transport_from_uri(request) || _normalize_transport(options[:transport])
      end

      # Returns the transport named by the Request-URI transport parameter.
      #
      # RFC 3261 Section 19.1.1: URI parameter names are case-insensitive.
      #
      # @param request [RSIP::Message::SIPRequest] the request to route
      # @return [Symbol, nil] normalized transport symbol, nil when the URI names none
      def _transport_from_uri(request)
        uri = request.request_uri
        return unless uri

        raw = uri.params.find { |name, _value| name.to_s.casecmp("transport").zero? }
        _normalize_transport(raw && raw.last)
      end

      # Normalize a transport name to a symbol.
      #
      # @param raw [String, Symbol, nil] transport name
      # @return [Symbol, nil] normalized transport symbol, nil when absent
      def _normalize_transport(raw)
        return if raw.nil? || raw.to_s.empty?

        raw.to_s.downcase.to_sym
      end

      # True when the Request-URI uses the sips: scheme.
      #
      # @param request [RSIP::Message::SIPRequest] the request to route
      # @return [Boolean]
      def _secure_request_uri?(request)
        uri = request.request_uri
        uri ? uri.schema.to_s.casecmp("sips").zero? : false
      end

      # Returns the URI of a WebSocket-backed transport, or nil for other transports.
      #
      # @param selected [Symbol] the selected transport key
      # @param transport [Object] the configured transport
      # @return [URI::Generic, nil]
      def _websocket_endpoint(selected, transport)
        return unless selected == :wss && transport.respond_to?(:url) && transport.url

        URI.parse(transport.url.to_s)
      end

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
