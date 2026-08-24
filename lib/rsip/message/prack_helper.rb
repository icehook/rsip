module RSIP
  module Message
    # Helpers for RFC 3262 (Reliability of Provisional Responses in SIP).
    #
    # RFC 3262 extends SIP to allow provisional responses (1xx) to be sent
    # reliably using an acknowledgment mechanism. A UAC that wishes to receive
    # reliable provisionals includes "Require: 100rel" (or "Supported: 100rel")
    # in its INVITE. The UAS that supports the extension includes "Require: 100rel"
    # and an RSeq header in any 1xx response it sends reliably. The UAC must then
    # send a PRACK request that acknowledges the provisional via an RAck header.
    #
    # This module provides:
    # - {.reliable_provisional?} -- tests whether a provisional response was sent reliably
    # - {.build_prack}           -- constructs the PRACK request for a given reliable 1xx
    #
    # @see https://tools.ietf.org/html/rfc3262 RFC 3262
    module PrackHelper
      extend self

      # Returns true when +response+ is a reliable provisional response as defined
      # by RFC 3262 Section 3.
      #
      # A reliable provisional is a 1xx (other than 100) that includes both an
      # RSeq header and a "Require: 100rel" header.
      #
      # @param response [RSIP::Message::SIPResponse] the candidate response
      # @return [Boolean]
      def reliable_provisional?(response)
        return false unless response.status_code >= 101 && response.status_code <= 199

        has_rseq = header_present?(response, "rseq")
        has_100rel = option_tag_present?(response, "require", "100rel")

        has_rseq && has_100rel
      end

      # Builds a PRACK request to acknowledge a reliable provisional response.
      #
      # RFC 3262 Section 4: the PRACK request copies the To, From, and Call-ID
      # from the dialog established by the original request. The RAck
      # header value is assembled from the RSeq of the provisional response and
      # the CSeq of the original INVITE.
      #
      # Note: Route/Record-Route headers are not copied automatically; pass them
      # via +additional_headers+ if required by the dialog's route set.
      #
      # @param provisional [RSIP::Message::SIPResponse] the reliable 1xx to acknowledge
      # @param original_request [RSIP::Message::SIPRequest] the request that triggered
      #   the provisional (typically an INVITE)
      # @param cseq [Integer] CSeq sequence number to use for the PRACK request
      # @param via [String, nil] optional Via header value (without "Via: " prefix)
      # @param max_forwards [Integer] Max-Forwards value (default 70)
      # @param additional_headers [Array<RSIP::Message::Header::GenericHeader>] extra headers
      # @return [RSIP::Message::SIPRequest]
      # @raise [ArgumentError] if +provisional+ has no RSeq header or is not a 1xx
      def build_prack(provisional, original_request, cseq:, via: nil, max_forwards: 70, additional_headers: [])
        rseq_value = extract_rseq(provisional)
        raise ArgumentError, "provisional response has no RSeq header" unless rseq_value

        unless provisional.status_code >= 101 && provisional.status_code <= 199
          raise ArgumentError, "build_prack requires a 1xx provisional response"
        end

        orig_cseq_num = extract_cseq_number(original_request)
        orig_method   = extract_cseq_method(original_request)

        rack_value = "#{rseq_value} #{orig_cseq_num} #{orig_method}"

        from_val = raw_header(original_request, "from")
        to_val   = raw_header(provisional, "to")
        call_id  = raw_header(original_request, "call-id")

        target_uri = to_uri_from_contact(provisional) ||
                     to_uri_from_to_header(provisional) ||
                     original_request.request_uri.to_s

        headers = []
        headers << Header.parse_line("From: #{from_val}")
        headers << Header.parse_line("To: #{to_val}")
        headers << Header.parse_line("Call-ID: #{call_id}")
        headers << Header.parse_line("CSeq: #{cseq} PRACK")
        headers << Header.parse_line("RAck: #{rack_value}")
        headers << Header.parse_line("Max-Forwards: #{max_forwards}")
        headers << Header.parse_line("Content-Length: 0")
        headers << Header.parse_line("Via: #{via}") if via

        if additional_headers.respond_to?(:each)
          additional_headers.each { |h| headers << h }
        end

        headers.compact!

        SIPRequest.build("PRACK", target_uri, "2.0", headers, "")
      end

      private

      # @api private
      def header_present?(message, name)
        headers = message.headers_by_key(name)
        headers && !headers.empty?
      end

      # @api private
      def option_tag_present?(message, header_name, tag)
        headers = message.headers_by_key(header_name)
        return false unless headers && !headers.empty?

        headers.any? do |h|
          h.value.to_s.split(/\s*,\s*/).map(&:strip).include?(tag)
        end
      end

      # @api private
      def extract_rseq(response)
        headers = response.headers_by_key("rseq")
        return nil unless headers && !headers.empty?

        pv = headers.first.parsed_value
        return nil unless pv

        obj = pv.object
        obj.is_a?(Integer) ? obj : obj.to_s.strip.to_i
      end

      # @api private
      def extract_cseq_number(request)
        headers = request.headers_by_key("cseq")
        return 1 unless headers && !headers.empty?

        pv = headers.first.parsed_value
        return 1 unless pv

        obj = pv.object
        case obj
        when Hash   then (obj["seq"] || obj["number"] || 1).to_i
        when String then obj.strip.split(/\s+/).first.to_i
        else 1
        end
      end

      # @api private
      def extract_cseq_method(request)
        headers = request.headers_by_key("cseq")
        return request.method if headers.nil? || headers.empty?

        pv = headers.first.parsed_value
        return request.method unless pv

        obj = pv.object
        case obj
        when Hash   then obj["method"] || request.method
        when String then obj.strip.split(/\s+/).last || request.method
        else request.method
        end
      end

      # @api private
      def raw_header(message, name)
        headers = message.headers_by_key(name)
        return "" unless headers && !headers.empty?

        headers.first.value.to_s.strip
      end

      # @api private
      def to_uri_from_contact(response)
        headers = response.headers_by_key("contact")
        return nil unless headers && !headers.empty?

        val = headers.first.value.to_s.strip
        # Extract URI from "<sip:...>" or bare "sip:..."
        m = val.match(/<([^>]+)>/) || val.match(/\A(\S+)/)
        m ? m[1] : nil
      end

      # @api private
      def to_uri_from_to_header(response)
        headers = response.headers_by_key("to")
        return nil unless headers && !headers.empty?

        val = headers.first.value.to_s.strip
        m = val.match(/<([^>]+)>/) || val.match(/\A(\S+)/)
        m ? m[1].split(";").first : nil
      end
    end
  end
end
