module RSIP
  module Message
    # Represents the body of a SIP message with MIME type interpretation,
    # Content-Length validation, and multipart body parsing support.
    #
    # RFC 3261 Section 7.4: SIP message body handling.
    # RFC 3261 Section 7.4.1: the default Content-Type for INVITE/200 OK is application/sdp.
    # RFC 3261 Section 7.4.2: the body byte length MUST match the Content-Length header.
    # RFC 2046: MIME multipart body format.
    class Body
      # Represents a parsed MIME type per RFC 2045.
      # Provides access to type, subtype, and parameter values.
      #
      # RFC 2045 Section 5: MIME Content-Type field.
      # RFC 2046: definition of MIME media types and subtypes.
      class MIMEType
        attr_reader :type, :subtype, :params

        # Matches "type/subtype" at the start of a Content-Type value.
        MIME_TYPE_REGEXP = %r{\A([A-Za-z0-9][A-Za-z0-9!#$&\-^_]*)/([A-Za-z0-9][A-Za-z0-9!#$&\-^_.+]*)}
        # Matches each ;key=value or ;key="value" parameter segment.
        MIME_PARAM_REGEXP = /;\s*([A-Za-z0-9_\-]+)\s*=\s*(?:"([^"]*)"|([^;"\s]*))/

        def initialize(type, subtype, params = {})
          @type = type.to_s.downcase
          @subtype = subtype.to_s.downcase
          @params = params.each_with_object({}) { |(k, v), h| h[k.to_s.downcase] = v }
        end

        # Returns the "type/subtype" string without parameters.
        # RFC 2045 Section 5: the full media type is "type/subtype".
        # @return [String]
        def full_type
          "#{@type}/#{@subtype}"
        end

        # Returns the full MIME type string including parameters.
        # @return [String]
        def to_s
          parts = [full_type]
          @params.each { |k, v| parts << "#{k}=#{v}" }
          parts.join("; ")
        end

        # Parses a Content-Type header value string into a {MIMEType}.
        # Returns nil if the string is blank or cannot be parsed.
        #
        # RFC 2045 Section 5: Content-Type: type/subtype; param=value.
        # RFC 2046: media type and subtype syntax.
        #
        # @param str [String, nil] raw Content-Type header value
        # @return [MIMEType, nil]
        def self.parse(str)
          return nil if str.nil? || str.strip.empty?

          m = str.match(MIME_TYPE_REGEXP)
          return nil unless m

          type = m[1].downcase
          subtype = m[2].downcase

          params = {}
          str[m.end(0)..-1].scan(MIME_PARAM_REGEXP) do |k, v_quoted, v_unquoted|
            params[k.downcase] = v_quoted || v_unquoted.to_s.strip
          end

          new(type, subtype, params)
        end
      end

      # Default Content-Type string when none is provided.
      # RFC 3261 Section 7.4.1: the default body type for INVITE/200 OK is application/sdp.
      # @return [String]
      DEFAULT_CONTENT_TYPE_STR = "application/sdp".freeze

      # Content-Type string for CPIM (Common Presence and Instant Messaging) bodies.
      # RFC 3862: CPIM message format for instant messaging sessions.
      # RFC 3428 Section 4: MESSAGE bodies default to text/plain when no Content-Type
      # is supplied, but message/cpim is used for structured message sessions.
      # @return [String]
      CPIM_CONTENT_TYPE = "message/cpim".freeze

      attr_reader :content

      # Initializes a Body with raw content and an optional Content-Type string.
      # content_type_str: raw value from the Content-Type header (may be nil).
      def initialize(content, content_type_str = nil)
        @content = content.to_s
        @raw_content_type = content_type_str
      end

      # Returns the parsed {MIMEType} for this body.
      # Falls back to application/sdp when no Content-Type is given.
      #
      # RFC 3261 Section 7.4.1: default Content-Type for INVITE/200 OK is application/sdp.
      #
      # @return [MIMEType]
      def content_type
        @content_type ||= MIMEType.parse(@raw_content_type || DEFAULT_CONTENT_TYPE_STR)
      end

      # Returns the byte length of the body content.
      # RFC 3261 Section 7.4.2: Content-Length MUST equal body length in octets (bytes).
      #
      # @return [Integer]
      def length
        @content.bytesize
      end

      # Returns true if this body's byte length matches the Content-Length header value.
      # Returns true when content_length_header is nil (no validation performed).
      #
      # RFC 3261 Section 7.4.2: the Content-Length header field MUST equal the
      # number of octets in the message-body.
      #
      # @param content_length_header [GenericHeader, nil] the Content-Length header object, or nil
      # @return [Boolean]
      def validate_against_header(content_length_header)
        return true if content_length_header.nil?

        declared = content_length_header.value.to_s.strip.to_i
        length == declared
      end

      # Returns true if this body's MIME type is multipart.
      # RFC 2046 Section 5: multipart media types encapsulate multiple body parts.
      # @return [Boolean]
      def multipart?
        content_type && content_type.type == "multipart"
      end

      # Parses a multipart body and returns an array of {Body} objects, one per part.
      # Each part is a {Body} whose content_type reflects the part's Content-Type header.
      # Returns an empty array when not multipart or when the boundary parameter is absent.
      #
      # RFC 2046 Section 5.1: multipart bodies are delimited by boundary strings.
      # RFC 2046 Section 5.1.1: the boundary parameter is mandatory for multipart types.
      #
      # @return [Array<Body>] parsed body parts; empty when not multipart or boundary absent
      def parse_multipart
        return [] unless multipart?

        boundary = content_type.params["boundary"]
        return [] unless boundary

        _split_multipart_parts(boundary)
      end

      # Returns true if this body is a CPIM message body.
      # RFC 3862: CPIM is the message format used for instant messaging sessions.
      # @return [Boolean]
      def cpim?
        content_type && content_type.full_type == "message/cpim"
      end

      # Returns true if this body is a text/plain body.
      # RFC 3428 Section 4: MESSAGE bodies default to text/plain.
      # @return [Boolean]
      def text_plain?
        content_type && content_type.full_type == "text/plain"
      end

      private

      def _split_multipart_parts(boundary)
        delimiter = "--#{boundary}"
        close_delimiter = "#{delimiter}--"

        parts = []
        state = :preamble
        current_ct = nil
        current_body_lines = []

        @content.each_line do |line|
          stripped = line.sub(/\r?\n\z/, "").rstrip

          if stripped == close_delimiter
            parts << _finalize_part(current_body_lines, current_ct) if state == :body
            break
          elsif stripped == delimiter
            parts << _finalize_part(current_body_lines, current_ct) if state == :body
            current_ct = nil
            current_body_lines = []
            state = :headers
          elsif state == :headers
            if stripped.empty?
              state = :body
            elsif stripped =~ /\AContent-Type:\s*(.+)/i
              current_ct = $1.strip
            end
          elsif state == :body
            current_body_lines << line
          end
          # state == :preamble: skip lines before the first boundary
        end

        parts
      end

      def _finalize_part(body_lines, ct)
        # RFC 2046 Section 5.1: the CRLF immediately before a boundary delimiter
        # is part of the delimiter, not the body content. Strip it here.
        body = body_lines.join.sub(/\r?\n\z/, "")
        Body.new(body, ct)
      end
    end
  end
end
