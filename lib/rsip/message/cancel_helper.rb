module RSIP
  module Message
    # Helpers for constructing and matching CANCEL requests per RFC 3261 Section 9.
    #
    # All methods are stateless and pure - no I/O or side effects.
    #
    # @see https://datatracker.ietf.org/doc/html/rfc3261#section-9 RFC 3261 Section 9
    module CancelHelper
      extend self

      # Builds a CANCEL request from an original INVITE request per RFC 3261 s.9.1.
      #
      # The CANCEL has the same Request-URI, Call-ID, From, To, and top Via as
      # the INVITE, and a CSeq with the same sequence number but method "CANCEL".
      # Route headers are also copied per RFC 3261 s.9.1.
      #
      # @param original_invite [SIPRequest] the INVITE to cancel
      # @return [SIPRequest] a new CANCEL SIPRequest
      def build_cancel(original_invite)
        uri = original_invite.heading[:uri]
        headers = []

        # RFC 3261 s.9.1: Call-ID, From, To MUST be identical to the request being cancelled.
        %w[call-id from to].each do |key|
          headers += original_invite.headers_by_key(key)
        end

        # RFC 3261 s.9.1: Via MUST have only one value equal to the first value in the INVITE.
        top_via = original_invite.headers_by_key("via").first
        if top_via
          first_via_value = top_via.value.to_s.split(",").first.to_s.strip
          via_header = Header.parse_line("Via: #{first_via_value}")
          headers << via_header if via_header
        end

        # RFC 3261 s.9.1: Route headers SHOULD be copied from the original request.
        headers += original_invite.headers_by_key("route")

        # RFC 3261 s.9.1: CSeq numeric part MUST match original; method is "CANCEL".
        cseq_header = original_invite.headers_by_key("cseq").first
        cseq_num = cseq_header ? (cseq_header.value.to_s.match(/(\d+)/)&.captures&.first || "1") : "1"
        headers << Header.parse_line("CSeq: #{cseq_num} CANCEL")

        # RFC 3261 s.8.1.1: Max-Forwards starts at 70.
        headers << Header.parse_line("Max-Forwards: 70")

        headers.compact!

        SIPRequest.build("CANCEL", uri, "2.0", headers)
      end

      # Determines whether a CANCEL request matches a given INVITE per RFC 3261 s.9.2.
      #
      # Matching criteria (all must hold):
      # - Same Call-ID
      # - Same From tag
      # - Same To tag (if present)
      # - Same CSeq sequence number (methods differ by definition)
      # - Same top Via branch parameter
      #
      # @param cancel_request [SIPRequest] the CANCEL request
      # @param invite_request [SIPRequest] the original INVITE
      # @return [Boolean]
      def matches_invite?(cancel_request, invite_request)
        return false unless cancel_request.call_id == invite_request.call_id

        cancel_cseq = _extract_cseq_number(cancel_request)
        invite_cseq = _extract_cseq_number(invite_request)
        return false unless cancel_cseq && invite_cseq && cancel_cseq == invite_cseq

        cancel_from_tag = _extract_tag(cancel_request, "from")
        invite_from_tag = _extract_tag(invite_request, "from")
        return false unless cancel_from_tag == invite_from_tag

        cancel_to_tag = _extract_tag(cancel_request, "to")
        invite_to_tag = _extract_tag(invite_request, "to")
        if cancel_to_tag || invite_to_tag
          return false unless cancel_to_tag == invite_to_tag
        end

        cancel_branch = _extract_via_branch(cancel_request)
        invite_branch = _extract_via_branch(invite_request)
        return false unless cancel_branch == invite_branch

        true
      end

      private

      # Extracts the CSeq sequence number from a request.
      #
      # @param request [SIPRequest]
      # @return [Integer, nil]
      def _extract_cseq_number(request)
        header = request.headers_by_key("cseq").first
        return unless header

        m = header.value.to_s.match(/(\d+)/)
        m ? m[1].to_i : nil
      end

      # Extracts the tag parameter from a From or To header value.
      #
      # @param request [SIPRequest]
      # @param header_name [String] "from" or "to"
      # @return [String, nil]
      def _extract_tag(request, header_name)
        header = request.headers_by_key(header_name).first
        return unless header

        m = header.value.to_s.match(/;tag=([^;,\s]+)/)
        m ? m[1] : nil
      end

      # Extracts the branch parameter from the top Via header.
      #
      # Splits the Via value on comma before extracting the branch to handle
      # comma-separated Via headers (e.g., "SIP/2.0/UDP host;branch=x,SIP/2.0/UDP host2").
      #
      # @param request [SIPRequest]
      # @return [String, nil]
      def _extract_via_branch(request)
        via = request.headers_by_key("via").first
        return unless via

        first_via = via.value.to_s.split(",").first.to_s
        m = first_via.match(/;branch=([^;,\s]+)/)
        m ? m[1] : nil
      end
    end
  end
end
