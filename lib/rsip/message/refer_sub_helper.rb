module RSIP
  module Message
    # Helpers for RFC 4488 Refer-Sub header handling.
    #
    # RFC 4488 Section 2 defines the Refer-Sub header for controlling the
    # implicit subscription created by REFER. A UAC can send "Refer-Sub: false"
    # to suppress the subscription and avoid the resulting NOTIFY dialog.
    #
    # This module provides:
    # - {.refer_sub_suppressed?} -- tests whether REFER subscription is suppressed
    # - {.add_refer_sub}         -- appends a Refer-Sub header
    # - {.suppress_subscription} -- convenience helper for Refer-Sub: false
    #
    # @see https://tools.ietf.org/html/rfc4488 RFC 4488
    module ReferSubHelper
      module_function

      REFER_SUB_HEADER_NAME = "Refer-Sub".freeze
      FALSE_VALUE = "false".freeze

      # Returns true when the request suppresses the implicit REFER subscription.
      #
      # RFC 4488 Section 2: the Refer-Sub header value "false" indicates that
      # the subscriber does not want the implicit subscription created by REFER.
      #
      # @param request [RSIP::Message::SIPRequest]
      # @return [Boolean] true when a Refer-Sub header is present with value
      #   "false", compared case-insensitively
      def refer_sub_suppressed?(request)
        headers = request.headers_by_key("refer-sub")
        return false unless headers && !headers.empty?

        headers.any? { |header| header.value.to_s.strip.downcase == FALSE_VALUE }
      end

      # Appends a Refer-Sub header to the supplied header array.
      #
      # RFC 4488 Section 2: Refer-Sub carries a boolean token, typically "true"
      # or "false", controlling the implicit REFER subscription.
      #
      # @param headers_array [Array<RSIP::Message::Header::GenericHeader>] header
      #   array to mutate
      # @param value [String, Symbol] Refer-Sub header value
      # @return [RSIP::Message::Header::GenericHeader] the appended header object
      def add_refer_sub(headers_array, value)
        header = Header.parse_line("#{REFER_SUB_HEADER_NAME}: #{value}")
        headers_array << header
        header
      end

      # Appends a Refer-Sub: false header to the supplied header array.
      #
      # RFC 4488 Section 2: "Refer-Sub: false" disables the implicit
      # subscription and related NOTIFY messages.
      #
      # @param headers_array [Array<RSIP::Message::Header::GenericHeader>] header
      #   array to mutate
      # @return [RSIP::Message::Header::GenericHeader] the appended header object
      def suppress_subscription(headers_array)
        add_refer_sub(headers_array, FALSE_VALUE)
      end
    end
  end
end
