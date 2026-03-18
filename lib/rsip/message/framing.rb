module RSIP
  module Message
    # RFC 3261 Section 7.5: Message Framing utilities.
    # Provides helpers for framing SIP message components (headers, body)
    # and validating the structural integrity of raw SIP messages.
    #
    # RFC 3261 Section 7.5: SIP messages are framed by CRLF sequences.
    # RFC 3261 Section 7.4.2: Content-Length MUST equal the body byte count.
    module Framing
      extend self

      # CRLF line terminator as required by RFC 3261 Section 7.
      # RFC 3261 Section 7.1 and 7.2: all lines in a SIP message are terminated by CRLF.
      CRLF = "\r\n".freeze
      # Double CRLF separator between the header section and the message body.
      # RFC 3261 Section 7: the empty line separating headers from body MUST be CRLF-CRLF.
      HEADER_BODY_SEPARATOR = "\r\n\r\n".freeze

      # Serializes an array of header objects into a CRLF-terminated header block string.
      # RFC 3261 Section 7.5: each header field line is CRLF-terminated.
      # RFC 3261 Section 12.2: header ordering must be preserved for dialog state.
      #
      # @param headers [Array<GenericHeader, String>, nil] header objects responding to #serialize, or strings
      # @return [String] CRLF-terminated header lines; empty string for nil or empty input
      def frame_headers(headers)
        return "" if headers.nil? || headers.empty?

        lines = headers.map do |h|
          h.respond_to?(:serialize) ? h.serialize : h.to_s
        end

        lines.join(CRLF) + CRLF
      end

      # Validates the body content against a declared Content-Length value and returns it.
      # RFC 3261 Section 7.4.2: the body MUST match Content-Length in octets.
      # RFC 3261 Section 7.5: body follows the CRLF-CRLF header/body separator.
      #
      # @param body_content [String, nil] body string to validate
      # @param content_length [Integer, String, nil] declared content length; nil skips validation
      # @return [String] body_content as-is when valid (or when content_length is nil)
      # @raise [SIPParserError] if body bytesize does not match the declared content_length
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

      # Validates the structural integrity of a raw SIP message string.
      # RFC 3261 Section 7.5: checks that the message is non-empty, has the
      # CRLF-CRLF header/body separator, has a Request-Line or Status-Line,
      # and that the body bytesize matches the Content-Length header when present.
      #
      # RFC 3261 Section 7: SIP message structure.
      # RFC 3261 Section 7.4.2: Content-Length MUST equal body byte count.
      # RFC 3261 Section 7.5: message framing requirements.
      #
      # @param raw_message [String] raw SIP message string to validate
      # @return [true] when the message is structurally valid
      # @raise [SIPParserError] with a descriptive message if any check fails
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
