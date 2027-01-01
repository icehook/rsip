module RSIP
  module Message
    # Helpers for RFC 3325 (private extensions for asserted identity).
    #
    # P-Asserted-Identity carries the identity a proxy verified by authentication;
    # P-Preferred-Identity carries the identity a user agent would like asserted.
    # Both are meaningful only inside a trust domain. Whether a node is trusted is
    # a property of the deployment, so it enters as a parameter here.
    #
    # This module provides:
    # - {.asserted_identities}  -- verified identities on a message
    # - {.preferred_identity}   -- identity the sender prefers
    # - {.valid_identity?}      -- the Section 9.1 value rules
    # - {.keep_asserted?}       -- Section 7 privacy gate for forwarding
    # - {.strip_asserted}       -- removes P-Asserted-Identity headers
    # - {.strip_preferred}      -- removes P-Preferred-Identity headers
    #
    # @see https://tools.ietf.org/html/rfc3325 RFC 3325
    module TrustedIdentityHelper
      extend self

      ASSERTED_HEADER = "P-Asserted-Identity".freeze
      PREFERRED_HEADER = "P-Preferred-Identity".freeze

      # RFC 3325 Section 9.1: the URI schemes an identity value may carry.
      IDENTITY_SCHEMES = %w[sip sips tel].freeze

      # RFC 3325 Section 7: the privacy token that demands identity removal.
      ID_PRIVACY = "id".freeze
      NO_PRIVACY = "none".freeze

      # Returns the asserted identities carried by the message.
      #
      # @param message [RSIP::Message::SIPRequest, RSIP::Message::SIPResponse]
      # @return [Array<RSIP::Message::SIPURI>] identities in header order
      def asserted_identities(message)
        identities(message, ASSERTED_HEADER)
      end

      # Returns the identity the sender prefers.
      #
      # @param message [RSIP::Message::SIPRequest, RSIP::Message::SIPResponse]
      # @return [RSIP::Message::SIPURI, nil] first preferred identity, nil when absent
      def preferred_identity(message)
        identities(message, PREFERRED_HEADER).first
      end

      # Returns the asserted identity a receiving UA may use.
      #
      # RFC 3325 Section 8: a UAS that receives P-Asserted-Identity from an
      # element it does not trust MUST NOT use the value, while it may use it
      # freely from a trusted source.
      #
      # @param message [RSIP::Message::SIPRequest, RSIP::Message::SIPResponse]
      # @param trusted_source [Boolean] whether the message arrived from a
      #   trusted element
      # @return [RSIP::Message::SIPURI, nil] the first identity, nil when the
      #   source is not trusted or the header is absent
      def asserted_identity(message, trusted_source:)
        return nil unless trusted_source

        asserted_identities(message).first
      end

      # Replaces asserted identities that arrived from an untrusted element.
      #
      # RFC 3325 Section 5: when the message came from an element the proxy does
      # not trust and it carries a sip, sips, or tel value, the proxy MUST replace
      # that value with a single proven URI or remove the header field. This
      # replaces the whole header field, which satisfies the removal alternative.
      #
      # @param headers_array [Array<RSIP::Message::Header::GenericHeader>] header
      #   array to mutate
      # @param identity [String, RSIP::Message::SIPURI, nil] identity produced by
      #   authentication, nil when none was produced
      # @return [Array<RSIP::Message::Header::GenericHeader>] the same array
      def sanitize_untrusted(headers_array, identity)
        strip_asserted(headers_array)
        return headers_array if identity.nil?

        uri = identity_uri(identity)
        headers_array << Header.parse_line("#{ASSERTED_HEADER}: <#{uri.full}>")
        headers_array
      end

      # Returns true when a value list satisfies the Section 9.1 rules.
      #
      # RFC 3325 Section 9.1: a header field value carries exactly one identity,
      # with one or two values per message. A single value is a sip, sips, or tel
      # URI; with two values one is sip or sips and the other is tel.
      #
      # @param values [Array<Object>] URIs or URI strings
      # @return [Boolean]
      def valid_identity?(values)
        list = Array(values).compact
        return false unless (1..2).cover?(list.size)

        schemes = list.map { |value| scheme_of(value) }
        return false if schemes.include?(nil)
        return true if schemes.size == 1

        schemes.uniq.size == 2 && schemes.include?("tel") &&
          (schemes.uniq - ["tel"]).all? { |scheme| %w[sip sips].include?(scheme) }
      end

      # Returns true when P-Asserted-Identity may reach the next hop.
      #
      # RFC 3325 Section 7: when the "id" privacy token is present, a proxy MUST
      # remove all P-Asserted-Identity values before forwarding to an element it
      # does not trust; "none" forbids any such removal. Without a Privacy header
      # the choice is local policy, and the RFC recommends keeping the values.
      #
      # RFC 3323 Section 4.2: "none" forbids removal only as a lone priv-value, so
      # a list that pairs it with "id" is malformed and "id" wins, matching
      # {PrivacyService}.
      #
      # @param trusted_next_hop [Boolean] whether the next hop is trusted
      # @param privacy_values [Array<String>] priv-values from the Privacy header
      # @return [Boolean]
      def keep_asserted?(trusted_next_hop:, privacy_values:)
        return true if trusted_next_hop

        values = Array(privacy_values).map { |value| value.to_s.downcase }
        return true if values == [NO_PRIVACY]

        !values.include?(ID_PRIVACY)
      end

      # Removes every P-Asserted-Identity header from a header array.
      #
      # @param headers_array [Array<RSIP::Message::Header::GenericHeader>] header
      #   array to mutate
      # @return [Array<RSIP::Message::Header::GenericHeader>] the same array
      def strip_asserted(headers_array)
        strip_header(headers_array, ASSERTED_HEADER)
      end

      # Removes every P-Preferred-Identity header from a header array.
      #
      # RFC 3325 Section 6: a proxy MUST remove the user-provided
      # P-Preferred-Identity header from any message it forwards.
      #
      # @param headers_array [Array<RSIP::Message::Header::GenericHeader>] header
      #   array to mutate
      # @return [Array<RSIP::Message::Header::GenericHeader>] the same array
      def strip_preferred(headers_array)
        strip_header(headers_array, PREFERRED_HEADER)
      end

      private

      # @param message [RSIP::Message::SIPRequest, RSIP::Message::SIPResponse]
      # @param header_name [String] header field name
      # @return [Array<RSIP::Message::SIPURI>] parsed identity values in order
      def identities(message, header_name)
        message.headers_by_key(header_name.downcase)
               .flat_map { |header| Header.split_header_values(header.value) }
               .filter_map { |entry| Parser.parse_address_of_record(entry) }
      end

      # RFC 3261 Section 7.3.3: header field names are case-insensitive.
      #
      # @param headers_array [Array<RSIP::Message::Header::GenericHeader>]
      # @param header_name [String] header field name
      # @return [Array<RSIP::Message::Header::GenericHeader>] the same array
      def strip_header(headers_array, header_name)
        canonical = Header.canonical_name(header_name)
        headers_array.reject! { |header| Header.canonical_name(header.key) == canonical }
        headers_array
      end

      # @param identity [Object] URI or URI string
      # @return [RSIP::Message::SIPURI] the identity as a URI
      # @raise [ArgumentError] when the identity is not a SIP or tel URI
      def identity_uri(identity)
        uri = identity.respond_to?(:full) ? identity : Parser.parse_address_of_record(identity.to_s.strip)
        unless uri.is_a?(SIPURI) && IDENTITY_SCHEMES.include?(scheme_of(uri))
          raise ArgumentError, "not a sip, sips, or tel identity: #{identity.inspect}"
        end

        uri
      end

      # @param value [Object] URI or URI string
      # @return [String, nil] lowercase scheme, nil when no scheme is present
      def scheme_of(value)
        text = value.respond_to?(:full) ? value.full : value.to_s
        match = text.to_s.match(/\A([A-Za-z][A-Za-z0-9+.-]*):/)
        match && match[1].downcase
      end
    end
  end
end
