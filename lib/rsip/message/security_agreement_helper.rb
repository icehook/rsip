module RSIP
  module Message
    # Helpers for RFC 3329 (Security Mechanism Agreement for SIP).
    #
    # RFC 3329 negotiates a security mechanism between a client and its
    # first-hop proxy with three header fields: Security-Client, Security-Server,
    # and Security-Verify. Each mechanism carries parameters and an optional q
    # value that orders preference (Section 2.2).
    #
    # This module reads the mechanism lists and performs the selection and
    # verification steps of Section 2.3.1. Establishing the mechanism itself (a
    # TLS handshake, an IPsec security association) stays with the caller.
    #
    # This module provides:
    # - {.mechanisms}     -- parsed mechanism list from one security header
    # - {.select}         -- the mechanism the client must choose
    #
    # @see https://tools.ietf.org/html/rfc3329 RFC 3329
    module SecurityAgreementHelper
      extend self

      # RFC 3329 Section 2.2: the three header fields that carry a mechanism list.
      SECURITY_HEADERS = %w[security-client security-server security-verify].freeze

      # RFC 3261 Section 25: qvalue is 0 to 1 with up to three decimals.
      QVALUE_REGEXP = /\A(?:0(?:\.\d{0,3})?|1(?:\.0{0,3})?)\z/.freeze

      # RFC 3329 Section 2.2: a mechanism without a q parameter has no stated
      # preference, so it sorts as the highest.
      DEFAULT_QVALUE = 1.0

      # RFC 3261 Section 25: a qvalue outside 0 to 1, or one that is not a number,
      # is not a preference at all, so it must not order the list.
      INVALID_QVALUE = 0.0

      # RFC 3329 Section 2.3.1: the option tag that starts the agreement and the
      # header fields that carry it.
      SEC_AGREE = "sec-agree".freeze
      REQUIRED_HEADERS = { "require" => "Require", "proxy-require" => "Proxy-Require" }.freeze

      # Header field names, RFC 3329 Section 2.2.
      SECURITY_CLIENT_NAME = "Security-Client".freeze
      SECURITY_SERVER_NAME = "Security-Server".freeze
      SECURITY_VERIFY_NAME = "Security-Verify".freeze

      # Returns the mechanisms listed in one security header field, in order.
      #
      # RFC 3329 Section 2.2: security-mechanism = mechanism-name *(SEMI
      # mechanism-parameters), and a header field may carry several mechanisms
      # separated by commas.
      #
      # @param message [RSIP::Message::SIPRequest, RSIP::Message::SIPResponse]
      # @param header_name [String] "security-client", "security-server", or
      #   "security-verify"
      # @return [Array<Hash>] one Hash per mechanism with "mechanism", "params",
      #   and "q"; empty when the header field is absent
      # @raise [ArgumentError] when +header_name+ is not one of the three headers
      def mechanisms(message, header_name)
        key = header_name.to_s.downcase
        unless SECURITY_HEADERS.include?(key)
          raise ArgumentError, "not a security agreement header: #{header_name}"
        end

        message.headers_by_key(key).flat_map { |header| Array(header.parsed_value&.object) }
               .map { |entry| normalize_entry(entry) }
      end

      # Returns the mechanism the client must choose.
      #
      # RFC 3329 Section 2.3.1: on receiving a Security-Server header field, the
      # client MUST choose the mechanism in the server's list with the highest q
      # value among the mechanisms it knows. Ties keep the server's order.
      #
      # @param server_mechanisms [Array<Hash>] Security-Server list
      # @param client_mechanisms [Array<Hash>] Security-Client list
      # RFC 3261 Section 25: a malformed qvalue is not a preference, so a
      # mechanism carrying one is skipped rather than selected.
      #
      # @return [Hash, nil] the chosen mechanism entry, or nil when the lists
      #   share no usable mechanism
      def select(server_mechanisms, client_mechanisms)
        known = Array(client_mechanisms).map { |mechanism| mechanism["mechanism"].to_s.downcase }
        candidates = Array(server_mechanisms).select do |mechanism|
          mechanism["q"] != INVALID_QVALUE && known.include?(mechanism["mechanism"].to_s.downcase)
        end

        candidates.max_by { |mechanism| mechanism["q"] }
      end

      # Returns true when a Security-Verify list matches the server's own list.
      #
      # RFC 3329 Section 2.3.1: the server MUST check that the mechanisms in
      # Security-Verify correspond to its static list. The lists are equivalent
      # only when they carry the same mechanisms in the same order and each
      # mechanism's parameters have the same values.
      #
      # @param verify_mechanisms [Array<Hash>] Security-Verify list
      # @param server_mechanisms [Array<Hash>] the server's own list
      # RFC 3261 Section 25: a malformed qvalue cannot confirm a list, so a pair
      # carrying one is treated as modified.
      #
      # @return [Boolean] true when the verify list was not modified
      def verified?(verify_mechanisms, server_mechanisms)
        verify = Array(verify_mechanisms)
        server = Array(server_mechanisms)
        return false unless verify.size == server.size
        return false if (verify + server).any? { |mechanism| mechanism["q"] == INVALID_QVALUE }

        verify.zip(server).all? do |ver, srv|
          ver["mechanism"].to_s.downcase == srv["mechanism"].to_s.downcase &&
            (ver["params"] || {}) == (srv["params"] || {})
        end
      end

      # Removes the "sec-agree" option tag from Require and Proxy-Require.
      #
      # RFC 3329 Section 2.3.1: once the verify list checks out, a proxy MUST
      # remove "sec-agree" from both header fields and remove a header field
      # whose values are all gone.
      #
      # @param headers_array [Array<RSIP::Message::Header::GenericHeader>] header
      #   array to mutate
      # @return [Array<RSIP::Message::Header::GenericHeader>] the same array
      def strip_sec_agree(headers_array)
        headers_array.reject! do |header|
          next false unless REQUIRED_HEADERS.key?(Header.canonical_name(header.key))

          remaining = header.value.to_s.split(/\s*,\s*/).reject do |value|
            value.strip.empty? || value.strip.downcase == SEC_AGREE
          end
          unless remaining.empty?
            header.value = remaining.join(", ")
            header.parsed = false
            header.parsed_value = nil
          end
          remaining.empty?
        end

        headers_array
      end

      # Appends a Security-Server header listing the given mechanisms.
      #
      # RFC 3329 Section 2.3.1: a 494 response MUST include a Security-Server
      # header field with the server's mechanisms, even when the lists share no
      # mechanism.
      #
      # @param headers_array [Array<RSIP::Message::Header::GenericHeader>] header
      #   array to mutate
      # @param mechanisms [Array<Hash>] mechanism entries from {.mechanisms}
      # @return [RSIP::Message::Header::GenericHeader] the appended header object
      def add_security_server(headers_array, mechanisms)
        add_mechanism_header(headers_array, SECURITY_SERVER_NAME, mechanisms)
      end

      # Adds the headers that open a security agreement.
      #
      # RFC 3329 Section 2.3.1: a client using the agreement MUST add a
      # Security-Client header field listing the mechanisms it supports, and MUST
      # add both a Require and a Proxy-Require header field with the value
      # "sec-agree". An option tag the message already carries is not duplicated.
      #
      # @param headers_array [Array<RSIP::Message::Header::GenericHeader>] header
      #   array to mutate
      # @param mechanisms [Array<Hash>] mechanism entries from {.mechanisms}
      # @return [Array<RSIP::Message::Header::GenericHeader>] the same array
      def add_client_headers(headers_array, mechanisms)
        add_mechanism_header(headers_array, SECURITY_CLIENT_NAME, mechanisms)

        REQUIRED_HEADERS.each do |key, name|
          next if option_tag_present?(headers_array, key, SEC_AGREE)

          headers_array << Header.parse_line("#{name}: #{SEC_AGREE}")
        end

        headers_array
      end

      # Adds the Security-Verify header that mirrors the server's list.
      #
      # RFC 3329 Section 2.3.1: every subsequent request to that server MUST carry
      # a Security-Verify header field mirroring the Security-Server list, so the
      # server can detect a bid-down attack.
      #
      # @param headers_array [Array<RSIP::Message::Header::GenericHeader>] header
      #   array to mutate
      # @param mechanisms [Array<Hash>] the server's mechanism list
      # @return [RSIP::Message::Header::GenericHeader, nil] the appended header
      def add_verify(headers_array, mechanisms)
        add_mechanism_header(headers_array, SECURITY_VERIFY_NAME, mechanisms)
      end

      private

      # Appends one security header carrying a mechanism list.
      #
      # @param headers_array [Array<RSIP::Message::Header::GenericHeader>]
      # @param header_name [String] header field name
      # @param mechanisms [Array<Hash>] mechanism entries
      # @return [RSIP::Message::Header::GenericHeader, nil] the appended header
      def add_mechanism_header(headers_array, header_name, mechanisms)
        entries = Array(mechanisms)
        return nil if entries.empty?

        value = entries.map { |mechanism| mechanism_value(mechanism) }.join(", ")
        header = Header.parse_line("#{header_name}: #{value}")
        headers_array << header
        header
      end

      # RFC 3261 Section 7.3.3: header field names are case-insensitive.
      #
      # @param headers_array [Array<RSIP::Message::Header::GenericHeader>]
      # @param key [String] lowercase header field name
      # @param tag [String] option tag to look for
      # @return [Boolean] true when the header already carries the option tag
      def option_tag_present?(headers_array, key, tag)
        canonical = Header.canonical_name(key)
        headers_array.any? do |header|
          Header.canonical_name(header.key) == canonical &&
            header.value.to_s.split(/\s*,\s*/).any? { |value| value.strip.downcase == tag }
        end
      end

      # Renders one mechanism entry back into header syntax.
      #
      # @param mechanism [Hash] "mechanism" and "params"
      # @return [String] "name;param=value"
      def mechanism_value(mechanism)
        params = mechanism["params"] || {}
        segments = params.map { |key, value| "#{key}=#{value}" }
        [mechanism["mechanism"], *segments].join(";")
      end

      # Returns the preference one entry states.
      #
      # RFC 3329 Section 2.2: a mechanism without "q" states no preference. A "q"
      # RFC 3261 Section 25 does not allow states none either, and it must not
      # read as the highest preference, so it reports {INVALID_QVALUE}.
      #
      # @param raw_q [String, nil] the "q" parameter as it appeared
      # @return [Float] the qvalue, {DEFAULT_QVALUE}, or {INVALID_QVALUE}
      def qvalue(raw_q)
        return DEFAULT_QVALUE if raw_q.nil?

        QVALUE_REGEXP.match?(raw_q.to_s) ? raw_q.to_f : INVALID_QVALUE
      end

      # Adds a "q" key to a parsed mechanism entry.
      #
      # @param entry [Hash] entry from SecurityMechanismHeader
      # @return [Hash] "mechanism", "params", and "q"
      def normalize_entry(entry)
        params = (entry["params"] || {}).transform_keys { |key| key.to_s.downcase }
        raw_q = params["q"]
        {
          "mechanism" => entry["mechanism"],
          "params" => params,
          "q" => qvalue(raw_q)
        }
      end
    end
  end
end
