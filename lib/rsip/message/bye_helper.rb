module RSIP
  module Message
    # Helpers for building BYE requests to terminate SIP sessions per RFC 3261 Section 15.
    module ByeHelper
      extend self

      # Builds a BYE request from established dialog state per RFC 3261 s.15.1.1.
      # Takes the Request-URI and Route values from {RSIP::Dialog#route_request},
      # so loose and strict route sets both follow the dialog rules, and increments
      # the dialog local CSeq.
      #
      # RFC 3261 Section 15.1.1: UAC behavior when sending a BYE.
      # RFC 3261 Section 12.2.1.1: request construction within a dialog.
      #
      # @param request [SIPRequest, nil] the BYE being routed; nil builds an empty
      #   request for {RSIP::Dialog#route_request}, which routes on dialog state
      # @param dialog [RSIP::Dialog] the established dialog to terminate; must respond
      #   to +route_request+, +local_uri+, +remote_uri+, +local_tag+, +remote_tag+,
      #   +call_id+, and +local_cseq+
      # @return [SIPRequest] a new BYE SIPRequest ready for transmission
      def build_bye(dialog, request = nil)
        routing     = dialog.route_request(request)
        request_uri = routing[:request_uri]
        cseq_num    = (dialog.local_cseq || 0) + 1

        from_val = "<#{dialog.local_uri.full}>;tag=#{dialog.local_tag}"
        to_val   = "<#{dialog.remote_uri.full}>;tag=#{dialog.remote_tag}"

        headers = []

        # RFC 3261 Section 12.2.1.1: include the Route values the dialog computed
        routing[:route_set].each do |uri|
          headers << Header.parse_line("Route: <#{uri.full}>")
        end

        headers << Header.parse_line("From: #{from_val}")
        headers << Header.parse_line("To: #{to_val}")
        headers << Header.parse_line("Call-ID: #{dialog.call_id}")
        headers << Header.parse_line("CSeq: #{cseq_num} BYE")
        headers << Header.parse_line("Max-Forwards: 70")
        headers.compact!

        SIPRequest.build("BYE", request_uri, "2.0", headers)
      end
    end
  end
end
