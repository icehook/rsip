module RSIP
  module Message
    class SIPRequest
      ANI_HEADERS = %w[p-charge-info p-preferred-identity p-asserted-identity from]

      attr_accessor :data, :heading, :headers

      def initialize(data = nil, heading = {}, headers = [])
        @data = data
        @heading = (heading || {}).with_indifferent_access
        @headers = headers
        @headers_map = {}.with_indifferent_access
        init_headers_map
      end

      def init_headers_map
        return unless @headers

        @headers.each do |header|
          key = header.format == 'compact' ? header.default_name.downcase.to_sym : header.key.downcase.to_sym

          if !@headers_map.has_key?(key)
            @headers_map[key] = [header]
          else
            @headers_map[key] << header
          end
        end
      end

      def method
        @heading[:method]
      end

      # RFC 3261 predicate methods for each supported request method.
      Parser::STRICT_REQUEST_METHODS.each do |m|
        define_method("#{m.downcase}?") { method == m }
      end

      # RFC 3261 Section 8.1.1.1 - Returns the Request-URI for INVITE requests.
      # Returns nil for non-INVITE messages.
      def invite_target
        return unless invite?

        request_uri
      end

      # RFC 3261 Section 17.2.3 - Computes a transaction identifier from the
      # branch parameter of the top Via header and the request method.
      # Returns nil if the top Via header or its branch parameter is missing.
      def transaction_id
        branch = _top_via_branch
        return unless branch

        txn_method =
          if invite? || ack? || cancel?
            "INVITE"
          else
            method
          end

        "#{branch}:#{txn_method}"
      end

      def request_uri(reload = false)
        if reload
          @request_uri
        else
          @request_uri = Parser.value_to_sip_uri @heading[:uri]
        end
      end

      def headers_by_key(key)
        k = key.is_a?(String) ? key.downcase : key
        @headers_map[k] || []
      end

      def sip_uris_by_key(key)
        uris = []

        headers_by_key(key).each do |h|
          uris += h.parsed_value.to_sip_uris
        end

        uris.compact!

        uris
      end

      def prefix(regexp = /^(.+\W{1})/)
        @prefix || request_uri.user.prefix(regexp)
      end

      attr_writer :prefix, :dialcode, :rn, :npdi, :ani

      def dialcode(regexp = /([\s\-+a-zA-Z0-9]*)$/)
        @dialcode || request_uri.user.dialcode(regexp)
      end

      def user
        request_uri.user
      end

      def rn(regexp = nil)
        @rn || request_uri.rn(regexp)
      end

      def npdi?
        request_uri.npdi?
      end

      def npdi
        @npdi || request_uri.npdi
      end

      def call_id
        return unless header = headers_by_key('call-id')[0]

        header.parsed_value.object
      end

      def ani(regexp = /(.*)/)
        return @ani if @ani

        ANI_HEADERS.each do |k|
          headers_by_key(k).each do |header|
            uris = header.parsed_value.to_sip_uris
            uris.each do |uri|
              return uri.user.dialcode(regexp) if uri && uri.user
            end
          end
        end

        nil
      end

      def build_sip_response(status, additional_headers = [], options = {})
        base_headers = @headers_map.values_at(*SIPResponse::BASE_HEADER_KEYS)
        base_headers.flatten!.compact!
        headers = Header.order_by_line_number base_headers
        headers += additional_headers if additional_headers.is_a?(Array)

        SIPResponse.build('2.0', status, headers, options)
      end

      def body
        @data.to_s.split("\r\n\r\n", 2)[1]
      end

      # Returns a Body object wrapping the raw body with MIME type interpretation.
      # Defaults to application/sdp for INVITE when no Content-Type header is present.
      # RFC 3261 Section 7.4.1
      def parsed_body
        body_str = body
        return nil if body_str.nil? || body_str.empty?

        ct_header = headers_by_key("content-type").first
        ct_str = ct_header ? ct_header.value : nil

        if ct_str.nil? && invite?
          ct_str = Body::DEFAULT_CONTENT_TYPE_STR
        end

        Body.new(body_str, ct_str)
      end

      def sdp
        body_content = body
        return nil if body_content.nil? || body_content.empty?
        RSIP::SDP.new(body_content)
      end

      def serialize
        @data
      end

      def to_s
        @data
      end

      def self.serialize_sip(start_line, headers, body_content, content_length_override = nil)
        lines = [start_line]
        (headers || []).each do |h|
          next unless h
          if content_length_override && h.is_a?(Header::ContentLengthHeader)
            lines << "#{h.key}: #{content_length_override}"
          else
            lines << h.serialize
          end
        end

        result = lines.join("\r\n") + "\r\n\r\n"
        if body_content && !body_content.empty?
          result += body_content
        end
        result
      end

      def to_sip_string(options = {})
        options = (options || {}).with_indifferent_access
        include_body = options.fetch(:body, true)

        uri_str = @heading[:uri].is_a?(SIPURI) ? @heading[:uri].full : @heading[:uri].to_s
        request_line = "#{@heading[:method]} #{uri_str} SIP/#{@heading[:version] || "2.0"}"

        body_content = nil
        if include_body
          body_value = body
          body_content = body_value.to_s if body_value
        end

        content_length = 0
        if include_body && body_content && !body_content.empty?
          content_length = body_content.bytesize
        end

        self.class.serialize_sip(
          request_line,
          @headers || [],
          include_body ? body_content : nil,
          content_length
        )
      end

      def self.build(method, uri, version = "2.0", headers = [], body = nil)
        request_uri = uri.is_a?(SIPURI) ? uri.full : uri.to_s
        top = "#{method} #{request_uri} SIP/#{version}"

        body_content = body ? body.to_s : nil

        data = serialize_sip(top, headers, body_content)

        heading = Parser.parse_request_line(top) || {}.with_indifferent_access

        new data, heading, headers
      end

      private

      # Extracts the branch parameter from the top Via header.
      # Returns nil if no Via header exists or no branch parameter is present.
      def _top_via_branch
        via_headers = headers_by_key("via")
        return unless via_headers && !via_headers.empty?

        parsed = via_headers.first.parsed_value
        return unless parsed && parsed.object.is_a?(Hash)

        params = parsed.object["params"]
        return unless params && params.respond_to?(:each_pair)

        branch = nil
        params.each_pair do |key, value|
          if key.to_s.downcase == "branch"
            branch = value
            break
          end
        end

        branch unless branch.nil? || branch.empty?
      end
    end
  end
end
