module RSIP
  module Message
    # Helpers for constructing SIP INFO requests (RFC 2976).
    module InfoHelper
      extend self

      # Builds an INFO request from explicit header and body components.
      #
      # RFC 2976 Section 2.3: the INFO request MAY contain a message body. The
      # body format and its Content-Type are defined by the extensions that use
      # INFO, not by RFC 2976, so both stay with the caller.
      #
      # RFC 2976 Section 2.4: the header rules for INFO follow those for BYE, so
      # the caller supplies the in-dialog From, To, Call-ID, and CSeq values.
      #
      # @param target_uri [String, SIPURI] Request-URI for INFO
      # @param from [String] From header value
      # @param to [String] To header value
      # @param call_id [String] Call-ID value
      # @param cseq [Integer] sequence number for CSeq
      # @param body [String] optional mid-session information
      # @param content_type [String, nil] Content-Type for the body
      # @param via [String, nil] optional Via header value, without the prefix
      # @param max_forwards [Integer] Max-Forwards value
      # @param additional_headers [Array<GenericHeader>] optional extra headers
      # @return [SIPRequest]
      def build_info(target_uri, from:, to:, call_id:, cseq:, body: "", content_type: nil,
                     via: nil, max_forwards: 70, additional_headers: [])
        payload = body.to_s
        from_value = header_value("From", from)
        to_value = header_value("To", to)
        call_id_value = header_value("Call-ID", call_id)
        via_value = header_value("Via", via) if via

        headers = []
        headers << Header.parse_line("From: #{from_value}")
        headers << Header.parse_line("To: #{to_value}")
        headers << Header.parse_line("Call-ID: #{call_id_value}")
        headers << Header.parse_line("CSeq: #{cseq} INFO")
        headers << Header.parse_line("Max-Forwards: #{max_forwards}")
        headers << Header.parse_line("Content-Type: #{content_type}") if content_type
        headers << Header.parse_line("Content-Length: #{payload.bytesize}")
        headers << Header.parse_line("Via: #{via_value}") if via

        headers = append_extra_headers(headers, additional_headers)

        SIPRequest.build("INFO", target_uri, "2.0", headers, payload)
      end

      private

      # Appends caller-supplied headers, tolerating nil.
      #
      # @param headers [Array<RSIP::Message::Header::GenericHeader>]
      # @param additional_headers [Array<RSIP::Message::Header::GenericHeader>, nil]
      # @return [Array<RSIP::Message::Header::GenericHeader>] the same array
      def append_extra_headers(headers, additional_headers)
        Array(additional_headers).compact.each { |header| headers << header }
        headers
      end

      # Rejects a value that would split its header line in two.
      #
      # @param name [String] header field name, used in the error message
      # @param value [Object] header value
      # @return [String] the value as text
      # @raise [ArgumentError] when the value contains a line break
      def header_value(name, value)
        text = value.to_s
        if text.include?("\r") || text.include?("\n")
          raise ArgumentError, "#{name} must not contain a line break"
        end

        text
      end
    end
  end
end
