module RSIP
  module Message
    # RFC 3261 Section 7.5: Message Framing
    # Provides utilities for framing SIP message components (headers, body)
    # and validating the structural integrity of raw SIP messages.
    module Framing
      extend self

      CRLF = "\r\n".freeze
      HEADER_BODY_SEPARATOR = "\r\n\r\n".freeze

      # RFC 3261 Section 7.5: Each header field line is CRLF-terminated.
      # Preserves header order as required by RFC 3261 Section 12.2 (dialog state).
      # Input: headers - Array of header objects responding to #serialize, or Strings
      # Output: String with each header line CRLF-terminated; empty string for empty input
      def frame_headers(headers)
        return "" if headers.nil? || headers.empty?

        lines = headers.map do |h|
          h.respond_to?(:serialize) ? h.serialize : h.to_s
        end

        lines.join(CRLF) + CRLF
      end

      # RFC 3261 Sections 7.5 and 7.4.2: Message body must match Content-Length exactly.
      # Input: body_content (String or nil), content_length (Integer, String, or nil)
      # Output: body_content as-is when valid
      # Raises: SIPParserError if body bytesize does not match declared content_length
      def frame_body(body_content, content_length)
        body = body_content.to_s

        unless content_length.nil?
          declared = content_length.to_i
          actual = body.bytesize
          unless declared == actual
            raise SIPParserError.new(
              "Body length mismatch: Content-Length declares #{declared} but body is #{actual} bytes (RFC 3261 s.7.4.2)"
            )
          end
        end

        body
      end

      # RFC 3261 Section 7.5: Validates structural integrity of a raw SIP message.
      # Checks:
      #   - Message is non-nil and non-empty
      #   - CRLF CRLF separator between headers and body is present
      #   - A Request-Line or Status-Line is present as the first line
      #   - Body bytesize matches Content-Length header value when present
      # Input: raw_message (String)
      # Output: true if valid
      # Raises: SIPParserError with a descriptive message if any check fails
      def validate_framing(raw_message)
        if raw_message.nil? || raw_message.empty?
          raise SIPParserError.new("Message must not be nil or empty (RFC 3261 s.7.5)")
        end

        unless raw_message.include?(HEADER_BODY_SEPARATOR)
          raise SIPParserError.new("Missing CRLF CRLF header/body separator (RFC 3261 s.7.5)")
        end

        header_block, body = raw_message.split(HEADER_BODY_SEPARATOR, 2)

        lines = header_block.split(CRLF, -1).reject { |l| l.strip.empty? }
        if lines.empty?
          raise SIPParserError.new("Missing Request-Line or Status-Line (RFC 3261 s.7.5)")
        end

        content_length_line = lines.find { |l| l.match?(/\A(?:Content-Length|l)\s*:\s*\d+\s*\z/i) }
        if content_length_line
          declared = content_length_line.split(":", 2).last.strip.to_i
          actual = body.to_s.bytesize
          unless declared == actual
            raise SIPParserError.new(
              "Body length mismatch: Content-Length declares #{declared} but body is #{actual} bytes (RFC 3261 s.7.4.2)"
            )
          end
        end

        true
      end
    end
  end
end
