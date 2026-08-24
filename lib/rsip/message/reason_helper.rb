module RSIP
  module Message
    # Helpers for RFC 3326 (The Reason Header Field for SIP).
    #
    # RFC 3326 defines the Reason header for carrying protocol-specific cause
    # information on requests such as BYE and CANCEL. A Reason header can carry
    # one or more reason-values, and multiple Reason headers can appear on the
    # same message.
    #
    # This module provides:
    # - {.reason_causes} -- parses all Reason header values into normalized hashes
    # - {.q850_cause}    -- extracts the first Q.850 or ISUP cause code
    # - {.sip_cause}     -- extracts the first SIP cause code
    # - {.reason_text}   -- extracts the first Reason text parameter
    # - {.add_reason}    -- appends a new Reason header to a headers array
    #
    # @see https://datatracker.ietf.org/doc/html/rfc3326 RFC 3326
    # @see RSIP::Message::Header.parse_line
    module ReasonHelper
      extend self

      REASON_HEADER_NAME = "Reason".freeze
      SIP_PROTOCOL = "SIP".freeze
      Q850_PROTOCOLS = %w[Q.850 ISUP].freeze

      # Parses all Reason header fields on a SIP message.
      #
      # RFC 3326 Section 2: a message can contain multiple Reason header fields,
      # and each field can carry one or more comma-separated reason-values.
      #
      # @param message [RSIP::Message::SIPRequest, RSIP::Message::SIPResponse]
      #   SIP message carrying zero or more Reason headers
      # @return [Array<Hash>] array of hashes with "protocol", "cause", and "text" keys
      # @see RSIP::Message::Header.parse_line
      def reason_causes(message)
        headers = message.headers_by_key("reason")
        return [] if headers.nil? || headers.empty?

        headers.each_with_object([]) do |header, reasons|
          reasons.concat(_parse_reason_header_value(header.value))
        end
      end

      # Returns the first Q.850 or ISUP cause code from a SIP message.
      #
      # RFC 3326 Section 2: Reason values identify the originating protocol and
      # may carry a protocol-specific cause parameter.
      #
      # @param message [RSIP::Message::SIPRequest, RSIP::Message::SIPResponse]
      #   SIP message carrying zero or more Reason headers
      # @return [Integer, nil] first Q.850 or ISUP cause code, or nil when absent
      # @see .reason_causes
      def q850_cause(message)
        reason = reason_causes(message).find do |entry|
          _q850_protocol?(entry["protocol"])
        end

        reason ? reason["cause"] : nil
      end

      # Returns the first SIP cause code from a SIP message.
      #
      # RFC 3326 Section 2: SIP-based reasons use the "SIP" protocol token and
      # may carry a numeric cause parameter.
      #
      # @param message [RSIP::Message::SIPRequest, RSIP::Message::SIPResponse]
      #   SIP message carrying zero or more Reason headers
      # @return [Integer, nil] first SIP cause code, or nil when absent
      # @see .reason_causes
      def sip_cause(message)
        reason = reason_causes(message).find do |entry|
          entry["protocol"].to_s.casecmp(SIP_PROTOCOL).zero?
        end

        reason ? reason["cause"] : nil
      end

      # Returns the text parameter from the first Reason value on a SIP message.
      #
      # RFC 3326 Section 2: the optional text parameter carries human-readable
      # protocol-specific detail for the associated reason-value.
      #
      # @param message [RSIP::Message::SIPRequest, RSIP::Message::SIPResponse]
      #   SIP message carrying zero or more Reason headers
      # @return [String, nil] first text parameter value, or nil when absent
      # @see .reason_causes
      def reason_text(message)
        reason = reason_causes(message).first
        reason ? reason["text"] : nil
      end

      # Appends a Reason header object to a headers array.
      #
      # RFC 3326 Section 2: a Reason header value begins with a protocol token
      # followed by zero or more protocol-specific parameters such as cause and
      # text.
      #
      # @param headers_array [Array<RSIP::Message::Header::GenericHeader>] array to
      #   append the generated header object to
      # @param protocol [String] Reason protocol token, such as "SIP" or "Q.850"
      # @param cause [Integer, nil] optional numeric cause code
      # @param text [String, nil] optional human-readable reason text
      # @return [RSIP::Message::Header::GenericHeader, nil] header object added to
      #   +headers_array+, or nil when the line could not be parsed
      # @see RSIP::Message::Header.parse_line
      def add_reason(headers_array, protocol:, cause: nil, text: nil)
        value = protocol.to_s.strip
        value += ";cause=#{cause.to_i}" unless cause.nil?
        value += ";text=\"#{_escape_reason_text(text)}\"" unless text.nil?

        header = Header.parse_line("#{REASON_HEADER_NAME}: #{value}")
        headers_array << header if header
        header
      end

      private

      # Parses one raw Reason header value into normalized reason hashes.
      #
      # @param value [String, nil] raw Reason header value
      # @return [Array<Hash>] normalized reason entries
      def _parse_reason_header_value(value)
        _split_quoted(value.to_s, ",").each_with_object([]) do |part, reasons|
          reason = _parse_reason_value(part)
          reasons << reason if reason
        end
      end

      # Parses one reason-value token into a normalized hash.
      #
      # @param value [String] one reason-value token
      # @return [Hash, nil] normalized reason hash or nil for blank input
      def _parse_reason_value(value)
        parts = _split_quoted(value.to_s.strip, ";")
        protocol = parts.shift.to_s.strip
        return nil if protocol.empty?

        reason = {
          "protocol" => protocol,
          "cause" => nil,
          "text" => nil
        }

        parts.each do |param|
          key, raw_value = param.to_s.split("=", 2)
          next if key.nil?

          normalized_key = key.to_s.strip.downcase
          normalized_value = _normalize_reason_param_value(raw_value)

          case normalized_key
          when "cause"
            reason["cause"] = normalized_value =~ /\A\d+\z/ ? normalized_value.to_i : nil
          when "text"
            reason["text"] = normalized_value
          end
        end

        reason
      end

      # Splits a string on a separator while preserving quoted segments.
      #
      # @param value [String] input string
      # @param separator [String] single-character separator
      # @return [Array<String>] split tokens without blank values
      def _split_quoted(value, separator)
        tokens = []
        current = +""
        quoted = false
        escaped = false

        value.to_s.each_char do |char|
          if escaped
            current << char
            escaped = false
            next
          end

          if char == "\\"
            current << char
            escaped = true
            next
          end

          if char == '"'
            current << char
            quoted = !quoted
            next
          end

          if char == separator && !quoted
            token = current.strip
            tokens << token unless token.empty?
            current = +""
            next
          end

          current << char
        end

        token = current.strip
        tokens << token unless token.empty?
        tokens
      end

      # Normalizes a Reason parameter value by trimming and unquoting it.
      #
      # @param value [String, nil] raw parameter value
      # @return [String, nil] normalized parameter value
      def _normalize_reason_param_value(value)
        return nil if value.nil?

        normalized = value.to_s.strip
        if normalized.start_with?('"') && normalized.end_with?('"') && normalized.length >= 2
          normalized = normalized[1..-2]
          normalized = normalized.gsub(/\\(["\\])/, "\\1")
        end

        normalized
      end

      # Escapes text for safe inclusion in a quoted Reason parameter.
      #
      # @param text [String] Reason text parameter
      # @return [String] escaped text
      def _escape_reason_text(text)
        text.to_s.gsub(/["\\]/) { |char| "\\#{char}" }
      end

      # Returns true when the protocol token denotes Q.850 or ISUP.
      #
      # @param protocol [String, nil] protocol token from a Reason value
      # @return [Boolean] true when the protocol maps to Q.850 signaling causes
      def _q850_protocol?(protocol)
        Q850_PROTOCOLS.include?(protocol.to_s.strip.upcase)
      end
    end
  end
end
