module RSIP
  module Message
    # Helpers for building BYE requests to terminate SIP sessions per RFC 3261 Section 15.
    module ByeHelper
      extend self

      # Builds a BYE request from established dialog state per RFC 3261 s.15.1.1.
      # Sets Request-URI to the dialog remote target, copies the route set as Route
      # headers, and increments the dialog local CSeq.
      #
      # RFC 3261 Section 15.1.1: UAC behavior when sending a BYE.
      # RFC 3261 Section 12.2.1.1: request construction within a dialog.
      #
      # @param dialog [RSIP::Dialog] the established dialog to terminate; must respond
      #   to +remote_target+, +route_set+, +local_uri+, +remote_uri+, +local_tag+,
      #   +remote_tag+, +call_id+, and +local_cseq+
      # @return [SIPRequest] a new BYE SIPRequest ready for transmission
      def build_bye(dialog)
        request_uri = dialog.remote_target
        cseq_num    = (dialog.local_cseq || 0) + 1

        from_val = "<#{dialog.local_uri.full}>;tag=#{dialog.local_tag}"
        to_val   = "<#{dialog.remote_uri.full}>;tag=#{dialog.remote_tag}"

        headers = []

        # RFC 3261 Section 12.2.1.1: include Route headers from the dialog route set
        dialog.route_set.each do |uri|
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
