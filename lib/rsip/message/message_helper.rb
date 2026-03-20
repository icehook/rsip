module RSIP
  module Message
    # Helpers for constructing SIP MESSAGE requests (RFC 3428).
    module MessageHelper
      extend self

      # Builds a MESSAGE request from explicit header/body components.
      #
      # RFC 3428 Section 4: MESSAGE bodies default to text/plain when no
      # Content-Type is supplied.
      #
      # @param target_uri [String, SIPURI] Request-URI for MESSAGE
      # @param body [String] message body content
      # @param from [String] From header value
      # @param to [String] To header value
      # @param call_id [String] Call-ID value
      # @param cseq [Integer] sequence number for CSeq
      # @param via [String, nil] optional Via header value (without "Via: " prefix)
      # @param content_type [String, nil] optional Content-Type; defaults to text/plain
      # @param max_forwards [Integer] Max-Forwards value
      # @param additional_headers [Array<GenericHeader>] optional extra headers
      # @return [SIPRequest]
      def build_message(target_uri, body:, from:, to:, call_id:, cseq:, via: nil, content_type: nil, max_forwards: 70, additional_headers: [])
        payload = body.to_s
        ct = content_type || "text/plain"

        headers = []
        headers << Header.parse_line("From: #{from}")
        headers << Header.parse_line("To: #{to}")
        headers << Header.parse_line("Call-ID: #{call_id}")
        headers << Header.parse_line("CSeq: #{cseq} MESSAGE")
        headers << Header.parse_line("Max-Forwards: #{max_forwards}")
        headers << Header.parse_line("Content-Type: #{ct}")
        headers << Header.parse_line("Content-Length: #{payload.bytesize}")
        headers << Header.parse_line("Via: #{via}") if via

        if additional_headers && additional_headers.respond_to?(:each)
          additional_headers.each { |h| headers << h }
        end

        headers.compact!

        SIPRequest.build("MESSAGE", target_uri, "2.0", headers, payload)
      end

      alias build build_message
    end
  end
end