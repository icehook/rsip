module RSIP
  module Message
    class SIPResponse
      BASE_HEADER_KEYS = %w[to from call-id cseq via max-forwards]

      attr_accessor :data, :heading, :headers

      def initialize(data = nil, heading = {}, headers = [])
        @data = data
        @heading = (heading || {}).with_indifferent_access
        @headers = headers
        @headers_map = {}.with_indifferent_access
        init_headers_map
      end

      def init_headers_map
        @headers_map = {}.with_indifferent_access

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

      def version
        @heading[:version]
      end

      def status
        status_code
      end

      def status_code
        @heading[:status].to_i if @heading[:status]
      end

      def reason
        @heading[:reason]
      end

      def headers_by_key(key)
        k = key.is_a?(String) ? key.downcase : key
        @headers_map && @headers_map.has_key?(k) ? @headers_map[k] : []
      end

      def sip_uris_by_key(key)
        uris = []

        headers_by_key(key).each do |h|
          uris += h.parsed_value.to_sip_uris
        end

        uris.compact!

        uris
      end

      def body
        @data.to_s.split("\r\n\r\n", 2)[1]
      end

      # Returns a Body object wrapping the raw body with MIME type interpretation.
      # Defaults to application/sdp for 200 OK when no Content-Type header is present.
      # RFC 3261 Section 7.4.1
      def parsed_body
        body_str = body
        return nil if body_str.nil? || body_str.empty?

        ct_header = headers_by_key("content-type").first
        ct_str = ct_header ? ct_header.value : nil

        # RFC 3261 Section 7.4.1: default type for 200 OK is application/sdp
        if ct_str.nil? && status_code == 200
          ct_str = Body::DEFAULT_CONTENT_TYPE_STR
        end

        Body.new(body_str, ct_str)
      end

      def serialize
        @data
      end

      def to_s
        @data
      end

      def to_sip_string(options = {})
        options = (options || {}).with_indifferent_access
        include_body = options.fetch(:body, true)

        response_line = "SIP/#{@heading[:version]} #{@heading[:status]} #{@heading[:reason]}"

        # Compute body content and its length once so Content-Length always matches
        body_content = nil
        if include_body
          body_content = body
        end
        content_length_value = body_content ? body_content.bytesize : 0

        lines = [response_line]
        has_content_length = false
        (@headers || []).each do |h|
          next unless h
          if h.is_a?(Header::ContentLengthHeader)
            has_content_length = true
            lines << "#{h.key}: #{content_length_value}"
          else
            lines << h.serialize
          end
        end

        # If no Content-Length header existed, add one using the computed length
        unless has_content_length
          lines << "Content-Length: #{content_length_value}"
        end

        result = lines.join("\r\n") + "\r\n\r\n"
        if include_body && body_content && !body_content.empty?
          result += body_content
        end
        result
      end

      def self.build(version, status, headers = [], options = {})
        heading = { version: version, status: status,
                    reason: options[:reason] || RSIP.response_codes[status.to_i] }

        top = "SIP/#{heading[:version]} #{heading[:status]} #{heading[:reason]}"

        lines = [top]

        headers.each do |header|
          lines << header.serialize if header
        end

        data = lines.join("\r\n") << "\r\n\r\n"

        new data, heading, headers
      end
    end
  end
end
