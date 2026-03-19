module RSIP
  module Message
    # Handles OPTIONS requests per RFC 3261 Section 11.
    #
    # Provides a stateless, pure builder for 200 OK responses to OPTIONS requests.
    # No I/O or threading is performed.
    module OptionsHandler
      extend self

      # Default methods reported in the Allow header.
      # RFC 3261 Section 11.2: SHOULD include Allow in 200 OK to OPTIONS.
      # @return [Array<String>]
      DEFAULT_ALLOW_METHODS = %w[INVITE ACK BYE CANCEL OPTIONS REGISTER].freeze

      # Default accepted content types reported in the Accept header.
      # @return [Array<String>]
      DEFAULT_ACCEPT = ["application/sdp"].freeze

      # Default accepted encodings reported in the Accept-Encoding header.
      # @return [Array<String>]
      DEFAULT_ACCEPT_ENCODING = ["identity"].freeze

      # Default accepted languages reported in the Accept-Language header.
      # @return [Array<String>]
      DEFAULT_ACCEPT_LANGUAGE = ["en"].freeze

      # Builds a 200 OK {SIPResponse} to an OPTIONS request per RFC 3261 s.11.2.
      #
      # Copies mandatory headers (Via, From, To, Call-ID, CSeq, Max-Forwards)
      # from the request and appends capability headers populated from +capabilities+
      # or from defaults.
      #
      # @param options_request [SIPRequest] the incoming OPTIONS SIP request
      # @param capabilities [Hash] optional capability overrides:
      #   - :allow [Array<String>] list of allowed methods (default: DEFAULT_ALLOW_METHODS)
      #   - :accept [Array<String>] accepted content types (default: DEFAULT_ACCEPT)
      #   - :accept_encoding [Array<String>] accepted encodings (default: DEFAULT_ACCEPT_ENCODING)
      #   - :accept_language [Array<String>] accepted languages (default: DEFAULT_ACCEPT_LANGUAGE)
      #   - :supported [Array<String>] supported extensions (default: [])
      #   - :contact [String] Contact URI string; omitted when nil (default: nil)
      # @return [SIPResponse] a fully constructed 200 OK response
      def build_response(options_request, capabilities: {})
        caps = capabilities.with_indifferent_access

        allow_value = (caps[:allow] || DEFAULT_ALLOW_METHODS).join(", ")
        accept_value = (caps[:accept] || DEFAULT_ACCEPT).join(", ")
        accept_encoding_value = (caps[:accept_encoding] || DEFAULT_ACCEPT_ENCODING).join(", ")
        accept_language_value = (caps[:accept_language] || DEFAULT_ACCEPT_LANGUAGE).join(", ")
        supported_value = (caps[:supported] || []).join(", ")
        contact_value = caps[:contact]

        capability_headers = []
        capability_headers << Header::GenericHeader.new("Allow", allow_value)
        capability_headers << Header::GenericHeader.new("Accept", accept_value)
        capability_headers << Header::GenericHeader.new("Accept-Encoding", accept_encoding_value)
        capability_headers << Header::GenericHeader.new("Accept-Language", accept_language_value)
        capability_headers << Header::GenericHeader.new("Supported", supported_value) unless supported_value.empty?
        capability_headers << Header::GenericHeader.new("Contact", contact_value) if contact_value

        options_request.build_sip_response(200, capability_headers)
      end
    end
  end
end
