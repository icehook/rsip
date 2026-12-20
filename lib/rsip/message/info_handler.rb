module RSIP
  module Message
    # Response policy for SIP INFO requests (RFC 2976 Section 2.2).
    #
    # RFC 2976 gives INFO no semantics of its own: they come from the body or from
    # headers defined by other documents. The UAS rules are therefore limited to
    # matching the request to a call leg and deciding whether the body is one it
    # understands.
    module InfoHandler
      extend self

      # Builds the UAS response to an INFO request.
      #
      # RFC 2976 Section 2.2: a request that matches no existing call leg MUST draw
      # a 481; a bodyless request on an existing call MUST draw a 200; a body the
      # server does not understand MUST draw a 415.
      #
      # @param info_request [RSIP::Message::SIPRequest] the INFO request
      # @param call_exists [Boolean] whether the request matches an existing call
      # @param supported_content_types [Array<String>] media types this server
      #   understands for INFO bodies
      # @return [RSIP::Message::SIPResponse]
      def build_response(info_request, call_exists:, supported_content_types: [])
        return info_request.build_sip_response(481) unless call_exists

        status = understands_body?(info_request, supported_content_types) ? 200 : 415
        info_request.build_sip_response(status)
      end

      private

      # Returns true when the request has no body, or its media type is supported.
      #
      # @param info_request [RSIP::Message::SIPRequest]
      # @param supported_content_types [Array<String>] media types
      # @return [Boolean]
      def understands_body?(info_request, supported_content_types)
        return true if info_request.body.to_s.empty?

        media_type = content_type_of(info_request)
        return false if media_type.nil?

        Array(supported_content_types).map { |type| type.to_s.split(";").first.strip.downcase }
                                      .include?(media_type)
      end

      # @param info_request [RSIP::Message::SIPRequest]
      # @return [String, nil] lowercase media type without parameters
      def content_type_of(info_request)
        header = info_request.headers_by_key("content-type").first
        return nil unless header

        header.value.to_s.split(";").first.to_s.strip.downcase
      end
    end
  end
end
