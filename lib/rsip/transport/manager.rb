module RSIP
  module Transport
    class Manager
      attr_reader :transports, :transaction_layer, :max_udp_bytes, :sent_by

      def initialize(transports = {}, options = {})
        options = (options || {}).with_indifferent_access
        @transports = (transports || {}).with_indifferent_access
        @transaction_layer = options[:transaction_layer]
        @max_udp_bytes = options[:max_udp_bytes] || 1300
        @sent_by = options[:sent_by] || "127.0.0.1:5060"
      end

      def select_transport(request, options = {})
        options = (options || {}).with_indifferent_access
        explicit = options[:transport]
        return explicit.to_sym if explicit

        payload_size = request.to_sip_string.bytesize
        payload_size > @max_udp_bytes ? :tcp : :udp
      end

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
