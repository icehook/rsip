module RSIP
  module Message
    # RFC 3261 Section 7.4: SIP message body handling.
    # Represents the body of a SIP message with MIME type interpretation,
    # Content-Length validation, and multipart body parsing support.
    # RFC Ref: RFC 3261 Section 7.4, RFC 3261 Section 7.4.2, RFC 2046
    class Body
      # Represents a parsed MIME type per RFC 2045.
      # Provides access to type, subtype, and parameter values.
      class MIMEType
        attr_reader :type, :subtype, :params

        # Matches "type/subtype" at the start of a Content-Type value.
        MIME_TYPE_REGEXP = %r{\A([A-Za-z0-9][A-Za-z0-9!#$&\-^_]*)/([A-Za-z0-9][A-Za-z0-9!#$&\-^_.+]*)}
        # Matches each ;key=value or ;key="value" parameter segment.
        MIME_PARAM_REGEXP = /;\s*([A-Za-z0-9_\-]+)\s*=\s*(?:"([^"]*)"|([^;"\s]*))/

        def initialize(type, subtype, params = {})
          @type = type.to_s.downcase
          @subtype = subtype.to_s.downcase
          @params = params.transform_keys { |k| k.to_s.downcase }
        end

        # Returns "type/subtype" without parameters.
        def full_type
          "#{@type}/#{@subtype}"
        end

        def to_s
          parts = [full_type]
          @params.each { |k, v| parts << "#{k}=#{v}" }
          parts.join("; ")
        end

        # Parses a Content-Type header value string into a MIMEType.
        # Returns nil if the string is blank or cannot be parsed.
        def self.parse(str)
          return nil if str.nil? || str.strip.empty?

          m = str.match(MIME_TYPE_REGEXP)
          return nil unless m

          type = m[1].downcase
          subtype = m[2].downcase

          params = {}
          str[m.end(0)..].scan(MIME_PARAM_REGEXP) do |k, v_quoted, v_unquoted|
            params[k.downcase] = v_quoted || v_unquoted.to_s.strip
          end

          new(type, subtype, params)
        end
      end

      # RFC 3261 Section 7.4.1: default body type for INVITE and 200 OK
      # when no Content-Type header is present.
      DEFAULT_CONTENT_TYPE_STR = "application/sdp".freeze

      attr_reader :content

      # Initializes a Body with raw content and an optional Content-Type string.
      # content_type_str: raw value from the Content-Type header (may be nil).
      def initialize(content, content_type_str = nil)
        @content = content.to_s
        @raw_content_type = content_type_str
      end

      # Returns the parsed MIMEType for this body.
      # Falls back to application/sdp (RFC 3261 s.7.4.1) when no type is given.
      def content_type
        @content_type ||= MIMEType.parse(@raw_content_type || DEFAULT_CONTENT_TYPE_STR)
      end

      # Returns the byte length of the body content.
      # RFC 3261 Section 7.4.2: body MUST match Content-Length in octets.
      def length
        @content.bytesize
      end

      # Returns true if this body's byte length matches the Content-Length header value.
      # Returns true when content_length_header is nil (no validation performed).
      # RFC 3261 Section 7.4.2
      def validate_against_header(content_length_header)
        return true if content_length_header.nil?

        declared = content_length_header.value.to_s.strip.to_i
        length == declared
      end

      # Returns true if this body's MIME type is multipart (RFC 2046 Section 5).
      def multipart?
        content_type && content_type.type == "multipart"
      end

      # Parses a multipart body and returns an array of Body objects, one per part.
      # Each part is a Body whose content_type reflects the part's Content-Type header.
      # Returns an empty array if not multipart or if the boundary parameter is absent.
      # RFC 2046 Section 5.1
      def parse_multipart
        return [] unless multipart?

        boundary = content_type.params["boundary"]
        return [] unless boundary

        _split_multipart_parts(boundary)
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
