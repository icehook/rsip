module RSIP
  module Message
    # Represents a parsed SIP request message (RFC 3261 Section 7.1).
    #
    # Provides access to request method, request URI, headers, and body.
    # Includes telecom-specific helpers for ANI, dial code, routing number (RN),
    # NPDI, and prefix extraction, making it suitable for carrier-grade SIP routing.
    #
    # @example Access a parsed INVITE
    #   req = RSIP::Message.parse(raw_sip_string)
    #   req.method         # => "INVITE"
    #   req.request_uri    # => #<RSIP::Message::SIPURI ...>
    #   req.ani            # => "+15551234567"
    #   req.rn             # => "15555550000"
    class SIPRequest
      # Headers inspected in order when extracting the ANI (originating number).
      # RFC 3261 P-Charge-Info, P-Preferred-Identity, P-Asserted-Identity, From.
      # @return [Array<String>]
      ANI_HEADERS = %w[p-charge-info p-preferred-identity p-asserted-identity from]

      # @return [String] raw SIP message string
      # @return [HashWithIndifferentAccess] parsed first-line heading (:method, :uri, :version)
      # @return [Array<GenericHeader>] ordered array of parsed header objects
      attr_accessor :data, :heading, :headers

      # @param data [String, nil] raw SIP message string
      # @param heading [Hash] parsed first-line heading with `:method`, `:uri`, and `:version` keys
      # @param headers [Array<GenericHeader>] ordered array of header objects
      def initialize(data = nil, heading = {}, headers = [])
        @data = data
        @heading = (heading || {}).with_indifferent_access
        @headers = headers
        @headers_map = {}.with_indifferent_access
        init_headers_map
      end

      # Builds the internal headers map from the headers array on initialization.
      # Groups headers by canonical name for O(1) lookup via {#headers_by_key}.
      # Compact header names are resolved to their standard names.
      # @return [void]
      def init_headers_map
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

      # Returns the SIP request method string (e.g., "INVITE", "BYE").
      # @return [String, nil]
      def method
        @heading[:method]
      end

      # RFC 3261 predicate methods for each supported request method.
      # Defines `invite?`, `ack?`, `bye?`, `cancel?`, `register?`, etc.
      # @return [Boolean]
      Parser::STRICT_REQUEST_METHODS.each do |m|
        define_method("#{m.downcase}?") { method == m }
      end

      # RFC 3261 Section 8.1.1.1 - Returns the Request-URI for INVITE requests.
      # Returns nil for non-INVITE messages.
      #
      # @return [SIPURI, nil]
      def invite_target
        return unless invite?

        request_uri
      end

      # RFC 3261 Section 17.2.3 - Computes a transaction identifier from the
      # branch parameter of the top Via header and the request method.
      # Returns nil if the top Via header or its branch parameter is missing.
      # INVITE, ACK, and CANCEL are grouped under "INVITE" for transaction matching.
      #
      # @return [String, nil] transaction ID string of the form "branch:method", or nil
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

      # Returns the parsed Request-URI as a {SIPURI} object.
      # The result is memoized after the first call. Pass +reload: true+ to
      # force re-parsing from the heading (e.g. after mutating the heading).
      #
      # @param reload [Boolean] when true, forces re-parsing and updates the cache
      # @return [SIPURI, nil]
      def request_uri(reload = false)
        return @request_uri if !reload && defined?(@request_uri)

        @request_uri = Parser.value_to_sip_uri @heading[:uri]
      end

      # Returns the Request-URI as it must be written on the wire.
      #
      # Oracle of the re-serialization contract: a target parsed from raw text keeps its
      # original percent escapes ({SIPURI#wire_uri}); a target that could not be parsed
      # (lenient mode) is returned as its raw request-target bytes; a request built by
      # {.build} returns its constructed URI. Callers rebuilding a request from parts
      # pass this value as the URI so the target survives unchanged.
      #
      # RFC 3261 Section 19.1.2: escaped octets in a Request-URI are component data.
      # RFC 3261 Section 7.1: the Request-URI is sent verbatim in the Request-Line.
      #
      # @return [String, nil] serializable request target
      def request_target
        uri = @heading[:uri]
        return (uri.is_a?(SIPURI) ? uri.wire_uri : uri.to_s) if uri

        @heading[:raw_uri]
      end

      # Returns all headers matching the given name.
      # Accepts both standard header names (e.g., "Via") and compact forms (e.g., "v").
      # Lookup is case-insensitive.
      #
      # @param key [String, Symbol] header name to look up
      # @return [Array<GenericHeader>] matching headers in message order; empty array if none
      def headers_by_key(key)
        k = key.is_a?(String) ? key.downcase : key
        @headers_map[k] || []
      end

      # Returns all SIP URIs parsed from headers matching the given name.
      # Uses {#headers_by_key} and extracts URIs via each header's `parsed_value`.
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

      # Returns the dialing prefix extracted from the Request-URI user part.
      # Delegates to the cached `@prefix` writer if set, otherwise uses the Request-URI.
      #
      # @param regexp [Regexp] pattern used to extract the prefix; default captures everything before the last non-word character
      # @return [String, nil]
      def prefix(regexp = /^(.+\W{1})/)
        @prefix || request_uri.user.prefix(regexp)
      end

      # @!attribute [w] prefix
      #   Overrides the prefix extracted from the Request-URI user part.
      # @!attribute [w] dialcode
      #   Overrides the dial code extracted from the Request-URI user part.
      # @!attribute [w] rn
      #   Overrides the routing number (RN) from the Request-URI.
      # @!attribute [w] npdi
      #   Overrides the NPDI parameter value from the Request-URI.
      # @!attribute [w] ani
      #   Overrides the originating number (ANI).
      attr_writer :prefix, :dialcode, :rn, :npdi, :ani

      # Returns the dial code extracted from the Request-URI user part.
      # Uses the cached `@dialcode` writer value if set.
      #
      # @param regexp [Regexp] pattern used to extract the dial code portion
      # @return [String, nil]
      def dialcode(regexp = /([\s\-+a-zA-Z0-9]*)$/)
        @dialcode || request_uri.user.dialcode(regexp)
      end

      # Returns the {SIPURI::SIPUser} object for the Request-URI user part.
      # @return [SIPURI::SIPUser, nil]
      def user
        request_uri.user
      end

      # Returns the routing number (RN) from the Request-URI.
      # Uses the cached `@rn` writer value if set.
      #
      # @param regexp [Regexp, nil] optional pattern to extract a portion of the RN value
      # @return [String, nil]
      def rn(regexp = nil)
        @rn || request_uri.rn(regexp)
      end

      # Returns true when the Request-URI indicates Number Portability Database Indication (NPDI).
      # @return [Boolean]
      def npdi?
        request_uri.npdi?
      end

      # Returns the NPDI parameter value from the Request-URI.
      # Uses the cached `@npdi` writer value if set.
      # @return [String, nil, false]
      def npdi
        @npdi || request_uri.npdi
      end

      # Returns the Call-ID header value as a string.
      # @return [String, nil]
      def call_id
        return unless header = headers_by_key("call-id")[0]

        header.parsed_value.object
      end

      # Returns the originating number (ANI) by searching {ANI_HEADERS} in order.
      # Returns the first non-nil dial code found in any of those headers.
      # Uses the cached `@ani` writer value if set.
      #
      # @param regexp [Regexp] pattern applied to the extracted user part
      # @return [String, nil]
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

      # Builds a {SIPResponse} from this request by copying mandatory headers.
      # Copies To, From, Call-ID, CSeq, Via, and Max-Forwards headers.
      #
      # @param status [Integer, String] SIP response status code
      # @param additional_headers [Array<GenericHeader>] extra headers to append
      # @param options [Hash] options forwarded to {SIPResponse.build}
      # @return [SIPResponse]
      def build_sip_response(status, additional_headers = [], options = {})
        base_headers = @headers_map.values_at(*SIPResponse::BASE_HEADER_KEYS)
        base_headers.flatten!.compact!
        headers = Header.order_by_line_number base_headers
        headers += additional_headers if additional_headers.is_a?(Array)

        SIPResponse.build("2.0", status, headers, options)
      end

      # Returns the raw body string (everything after the CRLF-CRLF separator).
      # Returns an empty string for messages that have no body content.
      # Result is memoized after the first call.
      # @return [String, nil]
      def body
        return @body_cache if defined?(@body_cache)

        @body_cache = @data.to_s.split("\r\n\r\n", 2)[1]
      end

      # Forces eager parsing of all header values and the request URI.
      #
      # After this call every header's {GenericHeader#parsed_value} has been
      # computed and the request URI is materialized. Calling this method more
      # than once is safe -- it is idempotent.
      #
      # @return [self]
      def force_parse!
        request_uri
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

      # Returns a deep plain-Ruby Hash representation of the entire request.
      #
      # Calls {#force_parse!} first so every header value is available.
      # All SIP URI objects are converted to plain hashes via {SIPURI#to_h}.
      # Headers that appear multiple times (e.g., Via, Contact) are represented
      # as Arrays under their canonical lowercase key.
      #
      # @example
      #   h = RSIP::Message.deep_parse(raw).to_h
      #   h['method']                          # => "INVITE"
      #   h['request_uri']['host']             # => "example.com"
      #   h['headers']['via'].first['host']    # => "proxy.example.com"
      #   h['headers']['cseq']['seq']          # => 1
      #
      # @return [Hash] plain hash with String keys:
      #   "type", "method", "request_uri", "version", "headers", "body"
      def to_h
        force_parse!
        headers_h = {}
        @headers_map.each do |key, hdrs|
          values = hdrs.map { |h| h.parsed_value&.to_plain }
          headers_h[key.to_s] = values.length == 1 ? values.first : values
        end
        # Lossless reconstruction data: the raw header lines, keyed apart from
        # the parsed values. Parsed plain values alone drop display names,
        # header params, and compact-form spellings, so from_h rebuilds from
        # these lines via Header.parse_line.
        headers_h["_raw"] = @headers.map(&:serialize)
        export = {
          "version_key" => 1,
          "type"        => "request",
          "method"      => method,
          "request_uri" => request_uri ? request_uri.to_h : nil,
          "version"     => @heading[:version],
          "headers"     => headers_h
        }
        BodyExport.encode(export, body)
      end

      # Returns a {Body} object wrapping the raw body with MIME type interpretation.
      # Defaults to application/sdp for INVITE requests when no Content-Type header is present.
      # RFC 3261 Section 7.4.1
      #
      # @return [Body, nil] parsed body, or nil when body is absent or empty
      def parsed_body
        body_str = body
        return nil if body_str.nil? || body_str.empty?

        ct_header = headers_by_key("content-type").first
        ct_str = ct_header ? ct_header.value : nil

        # RFC 3261 Section 7.4.1: default type for INVITE is application/sdp.
        # RFC 3428 Section 4: default type for MESSAGE is text/plain.
        if ct_str.nil? && invite?
          ct_str = Body::DEFAULT_CONTENT_TYPE_STR
        elsif ct_str.nil? && message?
          ct_str = "text/plain"
        end

        Body.new(body_str, ct_str)
      end

      # Returns an {RSIP::SDP} wrapper around the body content, or nil when the body is empty.
      # @return [RSIP::SDP, nil]
      def sdp
        body_content = body
        return nil if body_content.nil? || body_content.empty?
        RSIP::SDP.new(body_content)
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

      # Serializes a SIP request from its component parts into a raw SIP string.
      # Overrides the Content-Length header value with +content_length_override+ when provided.
      # Every Content-Length form is replaced by one header emitted at the
      # first one's position; a recognized field name keeps its spelling. When no
      # Content-Length is present, one is appended.
      #
      # @param start_line [String] the Request-Line (e.g., "INVITE sip:bob@example.com SIP/2.0")
      # @param headers [Array<GenericHeader>, nil] header objects to serialize
      # @param body_content [String, nil] body string to append after the blank line
      # @param content_length_override [Integer, nil] override value for Content-Length header
      # @return [String] complete raw SIP request string with CRLF framing
      def self.serialize_sip(start_line, headers, body_content, content_length_override = nil)
        lines = [start_line]
        content_length_written = false
        (headers || []).each do |h|
          next unless h
          if content_length_override && content_length_identity(h) == "content-length"
            next if content_length_written

            content_length_written = true
            lines << "#{content_length_key(h)}: #{content_length_override}"
          else
            lines << h.serialize
          end
        end
        lines << "Content-Length: #{content_length_override}" if content_length_override && !content_length_written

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
      # headers under one identity.
      # RFC 3261 Section 7.3.3: compact forms name the same header field.
      #
      # @param header [GenericHeader, Object] header object
      # @return [String] canonical lowercase name for the header class
      def self.content_length_identity(header)
        key = header.respond_to?(:key) ? header.key.to_s : ""
        return "content-length" if key.casecmp?("l") || key.casecmp?("content-length")

        header.respond_to?(:default_name) ? header.default_name.to_s.downcase : key.downcase
      end

      # @param header [GenericHeader] a Content-Length header
      # @return [String] original recognized field name, or the standard name
      def self.content_length_key(header)
        key = header.key.to_s
        key.casecmp?("l") || key.casecmp?("content-length") ? key : "Content-Length"
      end

      # Serializes this request to a complete raw SIP string.
      # Emits exactly one Content-Length carrying the actual body bytesize, and writes the
      # Request-URI through {#request_target} so an escaped or unparsed target is never lost.
      # The in-memory headers are not modified; {.build} applies the same byte count there.
      #
      # @param options [Hash] serialization options
      # @option options [Boolean] :body (true) include body in output
      # @return [String] complete raw SIP request string
      def to_sip_string(options = {})
        options = (options || {}).with_indifferent_access
        include_body = options.fetch(:body, true)

        request_line = "#{@heading[:method]} #{request_target} SIP/#{@heading[:version] || "2.0"}"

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

      # Builds a new {SIPRequest} from its component parts.
      #
      # @param method [String] SIP method name (e.g., "INVITE")
      # @param uri [String, SIPURI] Request-URI
      # @param version [String] SIP version string (default: "2.0")
      # @param headers [Array<GenericHeader>] header objects
      # @param body [String, nil] body content
      # @return [SIPRequest]
      def self.build(method, uri, version = "2.0", headers = [], body = nil)
        request_uri = uri.is_a?(SIPURI) ? uri.wire_uri : uri.to_s
        top = "#{method} #{request_uri} SIP/#{version}"

        body_content = body ? body.to_s : nil
        content_length = body_content && !body_content.empty? ? body_content.bytesize : 0

        data = serialize_sip(top, headers, body_content, content_length)
        headers = _with_content_length(headers, content_length)

        heading = Parser.parse_request_line(top) || { method: method, uri: nil, version: version, raw_uri: request_uri }.with_indifferent_access

        new data, heading, headers
      end

      # Returns a headers array in which every Content-Length form is one header whose
      # value is +content_length+. The surviving header is the first one found, whatever
      # its spelling; the array is reused unchanged when it already holds exactly one
      # correct header, and the caller's header objects are never mutated.
      #
      # @param headers [Array<GenericHeader>, nil] headers to normalize
      # @param content_length [Integer] body byte count to record
      # @return [Array<GenericHeader>] headers matching +content_length+
      def self._with_content_length(headers, content_length)
        current = headers || []
        kept = nil
        duplicates = false
        current.each do |header|
          next unless content_length_identity(header) == "content-length"

          if kept
            duplicates = true
          else
            kept = header
          end
        end

        if kept.nil?
          return current + [Header::ContentLengthHeader.new("Content-Length", content_length.to_s)]
        end

        key = content_length_key(kept)
        value = content_length.to_s
        return current if !duplicates && kept.is_a?(Header::ContentLengthHeader) && kept.key == key && kept.value == value

        replacement = Header::ContentLengthHeader.new(key, value)
        replacement.line_number = kept.line_number if kept.respond_to?(:line_number=)
        result = []
        placed = false
        current.each do |header|
          if content_length_identity(header) == "content-length"
            next if placed

            placed = true
            result << replacement
          else
            result << header
          end
        end
        result
      end

      private

      # Extracts the branch parameter from the top Via header using O(1) hash lookup.
      # Returns nil if no Via header exists or no branch parameter is present.
      # RFC 3261 Section 17.2.3: the branch param uniquely identifies a transaction.
      #
      # @return [String, nil]
      def _top_via_branch
        via_headers = headers_by_key("via")
        return unless via_headers && !via_headers.empty?

        parsed = via_headers.first.parsed_value
        return unless parsed && parsed.object.is_a?(Hash)

        params = parsed.object["params"]
        return unless params && params.respond_to?(:[])

        branch = params["branch"] || params[:branch]
        branch unless branch.nil? || branch.empty?
      end
    end
  end
end
