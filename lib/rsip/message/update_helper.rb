module RSIP
  module Message
    # Helpers for constructing and detecting UPDATE requests per RFC 3311.
    #
    # RFC 3311 defines the UPDATE method, which allows a client to update
    # session parameters without changing the state of the dialog. Unlike
    # re-INVITE, UPDATE can be sent before the initial INVITE is answered
    # (e.g., during early media).
    #
    # This module provides:
    # - {.build_update} -- constructs an UPDATE request from header/body components
    # - {.update_request?} -- detects whether a message is an UPDATE request
    #
    # @see https://datatracker.ietf.org/doc/html/rfc3311 RFC 3311
    module UpdateHelper
      module_function

      UPDATE_METHOD = "UPDATE".freeze

      # Builds an UPDATE request from explicit header/body components.
      #
      # RFC 3311 Section 4: UPDATE requests carry SDP body content for
      # session parameter negotiation. When a body is present and no
      # Content-Type is specified, this helper defaults to application/sdp.
      #
      # @param target_uri [String, SIPURI] Request-URI for UPDATE
      # @param from [String] From header value
      # @param to [String] To header value
      # @param call_id [String] Call-ID value
      # @param cseq [Integer] sequence number for CSeq
      # @param via [String, nil] optional Via header value (without "Via: " prefix)
      # @param max_forwards [Integer] Max-Forwards value (default 70)
      # @param additional_headers [Array<GenericHeader>] optional extra headers
      # @param content_type [String, nil] optional Content-Type; defaults to application/sdp when body present
      # @param body [String] message body content (default empty)
      # @return [SIPRequest]
      def build_update(target_uri, from:, to:, call_id:, cseq:, via: nil, max_forwards: 70, additional_headers: [], content_type: nil, body: "")
        payload = body.to_s
        ct = content_type || (payload.bytesize.positive? ? "application/sdp" : nil)

        headers = []
        headers << Header.parse_line("From: #{from}")
        headers << Header.parse_line("To: #{to}")
        headers << Header.parse_line("Call-ID: #{call_id}")
        headers << Header.parse_line("CSeq: #{cseq} UPDATE")
        headers << Header.parse_line("Max-Forwards: #{max_forwards}")
        headers << Header.parse_line("Content-Type: #{ct}") if ct
        headers << Header.parse_line("Content-Length: #{payload.bytesize}")
        headers << Header.parse_line("Via: #{via}") if via

        if additional_headers.respond_to?(:each)
          additional_headers.each { |h| headers << h }
        end

        headers.compact!

        SIPRequest.build("UPDATE", target_uri, "2.0", headers, payload)
      end

      alias build build_update

      # Returns true when +request+ is an UPDATE request.
      #
      # Checks that the message is a SIPRequest and its method is "UPDATE".
      #
      # @param request [RSIP::Message::SIPRequest, RSIP::Message::SIPResponse]
      # @return [Boolean]
      def update_request?(request)
        request.is_a?(SIPRequest) && request.method == UPDATE_METHOD
      end
    end
  end
end
