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

      # The capability headers and their defaults, in emission order.
      # @return [Hash{Symbol => Array<String>}]
      CAPABILITY_DEFAULTS = {
        :allow => DEFAULT_ALLOW_METHODS,
        :accept => DEFAULT_ACCEPT,
        :accept_encoding => DEFAULT_ACCEPT_ENCODING,
        :accept_language => DEFAULT_ACCEPT_LANGUAGE,
        :supported => []
      }.freeze

      # The header field each capability is reported in.
      # RFC 3261 Section 11.2: a 200 OK to OPTIONS lists the capabilities it
      # supports in the Allow, Accept, Accept-Encoding, Accept-Language, and
      # Supported header fields.
      # @return [Hash{Symbol => String}]
      CAPABILITY_HEADERS = {
        :allow => "Allow",
        :accept => "Accept",
        :accept_encoding => "Accept-Encoding",
        :accept_language => "Accept-Language",
        :supported => "Supported"
      }.freeze

      # Builds a 200 OK {SIPResponse} to an OPTIONS request per RFC 3261 s.11.2.
      #
      # Copies mandatory headers (Via, From, To, Call-ID, CSeq, Max-Forwards)
      # from the request and appends capability headers populated from +capabilities+
      # or from defaults. Values use the header class the parser would pick for
      # the same field, so a capability read from a built response and the same
      # capability read from a received one behave alike.
      #
      # @param options_request [SIPRequest] the incoming OPTIONS SIP request
      # @param capabilities [Hash] optional capability overrides; each value is an
      #   Array of tokens or a comma-separated String:
      #   - :allow [Array<String>, String] list of allowed methods (default: DEFAULT_ALLOW_METHODS)
      #   - :accept [Array<String>, String] accepted content types (default: DEFAULT_ACCEPT)
      #   - :accept_encoding [Array<String>, String] accepted encodings (default: DEFAULT_ACCEPT_ENCODING)
      #   - :accept_language [Array<String>, String] accepted languages (default: DEFAULT_ACCEPT_LANGUAGE)
      #   - :supported [Array<String>, String] supported extensions (default: [])
      #   - :contact [String] Contact URI string; omitted when nil (default: nil)
      #   An empty list omits that capability header.
      # @return [SIPResponse] a fully constructed 200 OK response
      def build_response(options_request, capabilities: {})
        caps = Hash(capabilities).with_indifferent_access
        capability_headers = []

        CAPABILITY_HEADERS.each do |key, name|
          tokens = capability_tokens(caps[key].nil? ? CAPABILITY_DEFAULTS[key] : caps[key])
          capability_headers << Header.parse_line("#{name}: #{tokens.join(', ')}") unless tokens.empty?
        end

        contact_value = caps[:contact]
        capability_headers << Header.parse_line("Contact: #{contact_value}") if contact_value

        options_request.build_sip_response(200, capability_headers)
      end

      private

      # Normalizes one capability value into its tokens.
      #
      # RFC 3261 Section 7.3.1: a list-valued header field may carry its values
      # on one line separated by commas, so a String is accepted as that line.
      #
      # @param value [Array, String, nil] capability value
      # @return [Array<String>] non-empty tokens in order
      def capability_tokens(value)
        return value.split(/\s*,\s*/).reject(&:empty?) if value.is_a?(String)

        Array(value).map(&:to_s).reject(&:empty?)
      end
    end
  end
end
