module RSIP
  module Message
    # Represents a parsed SIP response message (RFC 3261 Section 7.2).
    #
    # Provides access to status code, reason phrase, version, headers, and body.
    # Supports building new responses via {.build} and serialization via {#to_sip_string}.
    #
    # @example Build a 200 OK response from an INVITE
    #   response = request.build_sip_response(200)
    #   response.status_code  # => 200
    #   response.reason       # => "OK"
    class SIPResponse
      # Header names that are copied from a request into its response.
      # RFC 3261 Section 8.2.6.2 requires all but Content-Length to be copied.
      # RFC 3261 Section 20 Table 2 makes Max-Forwards request-only, so it is not copied.
      # @return [Array<String>]
      BASE_HEADER_KEYS = %w[to from call-id cseq via]

      # @return [String] raw SIP message string
      # @return [HashWithIndifferentAccess] parsed first-line heading
      # @return [Array<GenericHeader>] ordered array of parsed header objects
      attr_accessor :data, :heading, :headers

      # @param data [String, nil] raw SIP message string
      # @param heading [Hash] parsed status-line heading with `:version`, `:status`, and `:reason` keys
      # @param headers [Array<GenericHeader>] ordered array of header objects
      def initialize(data = nil, heading = {}, headers = [])
        @data = data
        @heading = (heading || {}).with_indifferent_access
        @headers = headers
        @headers_map = {}.with_indifferent_access
        init_headers_map
      end

      # Builds the internal headers map from the headers array on initialization.
      # @return [void]
      def init_headers_map
        @headers_map = {}.with_indifferent_access

        return unless @headers

        @headers.each do |header|
          key = header.format == "compact" ? header.default_name.downcase.to_sym : header.key.downcase.to_sym

          if !@headers_map.has_key?(key)
            @headers_map[key] = [header]
          else
            @headers_map[key] << header
          end
        end
      end

      # Returns the SIP version string (e.g., "2.0").
      # @return [String, nil]
      def version
        @heading[:version]
      end

      # Returns the numeric status code. Alias for {#status_code}.
      # @return [Integer, nil]
      def status
        status_code
      end

      # Returns the numeric status code as an Integer.
      # @return [Integer, nil]
      def status_code
        @heading[:status].to_i if @heading[:status]
      end

      # Returns the reason phrase string (e.g., "OK", "Not Found").
      # @return [String, nil]
      def reason
        @heading[:reason]
      end

      # Returns the SIP method from the CSeq header, or nil when absent.
      # Useful for determining which request method this response corresponds to
      # (e.g., MESSAGE, INVITE, BYE).
      #
      # RFC 3261 Section 20.16: CSeq header contains a sequence number and method.
      #
      # @return [String, nil]
      def cseq_method
        cseq_headers = headers_by_key("cseq")
        return nil if cseq_headers.empty?

        pv = cseq_headers.first.parsed_value
        return nil unless pv && pv.object.is_a?(Hash)

        pv.object["method"]
      end

      # Returns true when this response corresponds to a MESSAGE request.
      # RFC 3428: MESSAGE requests are answered by normal SIP 200 OK responses.
      #
      # @return [Boolean]
      def message?
        cseq_method == "MESSAGE"
      end

      # Returns all headers matching the given name.
      # Accepts both standard header names and compact forms.
      # Lookup is case-insensitive.
      #
      # @param key [String, Symbol] header name to look up
      # @return [Array<GenericHeader>] matching headers; empty array if none
      def headers_by_key(key)
        k = key.is_a?(String) ? key.downcase : key
        @headers_map && @headers_map.has_key?(k) ? @headers_map[k] : []
      end

      # Returns all SIP URIs parsed from headers matching the given name.
      #
      # @param key [String, Symbol] header name to look up
      # @return [Array<SIPURI>] parsed SIP URIs; empty array if none
      def sip_uris_by_key(key)
        uris = []

        headers_by_key(key).each do |h|
          uris += h.parsed_value.to_sip_uris
        end

        uris.compact!

        uris
      end

      # Returns the raw body string (everything after the CRLF-CRLF separator).
      # Returns an empty string for messages that have no body content.
      # Result is memoized after the first call.
      # @return [String, nil]
      def body
        return @body_cache if defined?(@body_cache)

        @body_cache = @data.to_s.split("\r\n\r\n", 2)[1]
      end

      # Forces eager parsing of all header values in this response.
      #
      # After this call every header's {GenericHeader#parsed_value} has been
      # computed. Calling this method more than once is safe -- it is idempotent.
      #
      # @return [self]
      def force_parse!
        @headers.each { |h| h.parsed_value }
        self
      end

      # Returns true when every header in this message has been parsed.
      #
      # A header is considered parsed once its {GenericHeader#parsed_value} has
      # been accessed (either manually or via {#force_parse!}). An empty headers
      # array returns true (nothing left to parse).
      #
      # @return [Boolean]
      def fully_parsed?
        @headers.all?(&:parsed?)
      end

      # Returns a deep plain-Ruby Hash representation of the entire response.
      #
      # Calls {#force_parse!} first so every header value is available.
      # All SIP URI objects are converted to plain hashes via {SIPURI#to_h}.
      # Headers that appear multiple times are represented as Arrays under
      # their canonical lowercase key.
      #
      # @example
      #   h = RSIP::Message.deep_parse(raw).to_h
      #   h['type']          # => "response"
      #   h['status_code']   # => 200
      #   h['reason']        # => "OK"
      #   h['headers']['via'].first['host']  # => "proxy.example.com"
      #
      # @return [Hash] plain hash with String keys:
      #   "type", "version", "status_code", "reason", "headers", "body"
      def to_h
        force_parse!
        headers_h = {}
        @headers_map.each do |key, hdrs|
          values = hdrs.map { |h| h.parsed_value&.to_plain }
          headers_h[key.to_s] = values.length == 1 ? values.first : values
        end
        # Lossless reconstruction data: raw header lines alongside the parsed
        # values, mirroring SIPRequest#to_h. See the note there.
        headers_h["_raw"] = @headers.map(&:serialize)
        export = {
          "version_key" => 1,
          "type"        => "response",
          "version"     => version,
          "status_code" => status_code,
          "reason"      => reason,
          "headers"     => headers_h
        }
        BodyExport.encode(export, body)
      end

      # Returns a {Body} object wrapping the raw body with MIME type interpretation.
      # Defaults to application/sdp for 200 OK when no Content-Type header is present.
      # RFC 3261 Section 7.4.1
      #
      # @return [Body, nil] parsed body, or nil when body is absent or empty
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

      # Returns the raw SIP message string.
      # @return [String, nil]
      def serialize
        @data
      end

      # Returns the raw SIP message string (alias for {#serialize}).
      # @return [String, nil]
      def to_s
        @data
      end

      # Serializes this response to a complete raw SIP string.
      # Recalculates Content-Length to match the actual body bytesize.
      # Adds a Content-Length header if one is not already present.
      #
      # @param options [Hash] serialization options
      # @option options [Boolean] :body (true) include body in output
      # @return [String] complete raw SIP response string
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

      # Builds a new {SIPResponse} from its component parts.
      #
      # @param version [String] SIP version string (e.g., "2.0")
      # @param status [Integer, String] response status code
      # @param headers [Array<GenericHeader>] header objects to include
      # @param options [Hash] build options
      # @option options [String] :reason override reason phrase (default: derived from {RSIP::RESPONSE_CODES})
      # @return [SIPResponse]
      def self.build(version, status, headers = [], options = {})
        heading = { version: version, status: status,
                    reason: options[:reason] || RSIP.response_codes[status.to_i] }

        top = "SIP/#{heading[:version]} #{heading[:status]} #{heading[:reason]}"

        data = serialize_sip(top, headers, options[:body])

        new data, heading, headers
      end

      # Serializes a SIP response from its component parts into a raw SIP string.
      # Mirrors {SIPRequest.serialize_sip} so reconstruction paths share one
      # framing implementation. Emits a Content-Length matching the body
      # bytesize, replacing any supplied Content-Length header.
      #
      # @param start_line [String] the Status-Line (e.g., "SIP/2.0 200 OK")
      # @param headers [Array<GenericHeader>, nil] header objects to serialize
      # @param body_content [String, nil] body string to append after the blank line
      # @return [String] complete raw SIP response string with CRLF framing
      def self.serialize_sip(start_line, headers, body_content = nil)
        content_length = body_content && !body_content.empty? ? body_content.bytesize : 0
        lines = [start_line]
        content_length_written = false
        (headers || []).each do |h|
          next unless h
          if content_length_identity(h) == "content-length"
            next if content_length_written

            content_length_written = true
            lines << "#{content_length_key(h)}: #{content_length}"
          else
            lines << h.serialize
          end
        end
        lines << "Content-Length: #{content_length}" unless content_length_written

        result = lines.join("\r\n") + "\r\n\r\n"
        if body_content && !body_content.empty?
          if Encoding.compatible?(result, body_content)
            result << body_content
          else
            result.force_encoding(Encoding::BINARY) << body_content.b
          end
        end
        result
      end

      # Groups the compact alias, the standard name, and typed Content-Length
      # headers under one identity. Delegates to {SIPRequest.content_length_identity}.
      #
      # @param header [GenericHeader, Object] header object
      # @return [String] canonical lowercase name for the header class
      def self.content_length_identity(header)
        SIPRequest.content_length_identity(header)
      end

      # @param header [GenericHeader] a Content-Length header
      # @return [String] original recognized field name, or the standard name
      def self.content_length_key(header)
        SIPRequest.content_length_key(header)
      end
    end
  end
end
