module RSIP
  module Message
    # Helpers for RFC 3515 (The SIP Refer Method).
    #
    # RFC 3515 defines the REFER method, which asks the recipient to contact a
    # third party indicated in the Refer-To header. This is the foundation of
    # SIP call transfer: the transferring party sends a REFER to the transferee
    # pointing to the transfer target.
    #
    # This module provides:
    # - {.build_refer}    -- constructs a REFER request for a given transfer target
    # - {.refer_target}   -- extracts the Refer-To URI from a received REFER request
    # - {.refer_request?} -- tests whether a SIP request is a REFER
    #
    # @see https://tools.ietf.org/html/rfc3515 RFC 3515
    module ReferHelper
      module_function

      # Builds a REFER request directed at +target_uri+ instructing the recipient
      # to contact +refer_to_uri+.
      #
      # RFC 3515 Section 2.1: the REFER method includes a mandatory Refer-To header
      # that specifies the resource the recipient is asked to contact.
      #
      # @param target_uri [String, SIPURI] the SIP URI of the UA to send REFER to
      # @param refer_to_uri [String] the transfer target URI (Refer-To value)
      # @param from [String] From header value
      # @param to [String] To header value
      # @param call_id [String] Call-ID value
      # @param cseq [Integer] CSeq sequence number
      # @param via [String, nil] optional Via header value (without "Via: " prefix)
      # @param max_forwards [Integer] Max-Forwards value (default 70)
      # @param additional_headers [Array<RSIP::Message::Header::GenericHeader>] extra headers
      # @return [RSIP::Message::SIPRequest]
      def build_refer(target_uri, refer_to_uri:, from:, to:, call_id:, cseq:,
                      via: nil, max_forwards: 70, additional_headers: [])
        headers = []
        headers << Header.parse_line("From: #{from}")
        headers << Header.parse_line("To: #{to}")
        headers << Header.parse_line("Call-ID: #{call_id}")
        headers << Header.parse_line("CSeq: #{cseq} REFER")
        normalized_refer_to = refer_to_uri.to_s.strip
        headers << Header.parse_line("Refer-To: #{normalized_refer_to.start_with?('<') ? normalized_refer_to : "<#{normalized_refer_to}>"}")
        headers << Header.parse_line("Max-Forwards: #{max_forwards}")
        headers << Header.parse_line("Content-Length: 0")
        headers << Header.parse_line("Via: #{via}") if via

        if additional_headers.respond_to?(:each)
          additional_headers.each { |h| headers << h }
        end

        headers.compact!

        SIPRequest.build("REFER", target_uri, "2.0", headers, "")
      end

      # Extracts the Refer-To URI string from a REFER request.
      #
      # RFC 3515 Section 2.1: the Refer-To header is a mandatory SIP URI or
      # absolute URI, optionally enclosed in angle brackets and carrying
      # header parameters.
      #
      # @param request [RSIP::Message::SIPRequest]
      # @return [String, nil] the URI string, or nil if the header is absent
      def refer_target(request)
        headers = request.headers_by_key("refer-to")
        return nil unless headers && !headers.empty?

        val = headers.first.value.to_s.strip
        Parser.parse_uri_from_address_of_record(val)
      end

      # Returns true when +request+ is a REFER request.
      #
      # @param request [RSIP::Message::SIPRequest]
      # @return [Boolean]
      def refer_request?(request)
        request.respond_to?(:method) && request.method.to_s.upcase == "REFER"
      end
    end
  end
end
