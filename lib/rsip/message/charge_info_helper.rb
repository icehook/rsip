module RSIP
  module Message
    # Helpers for RFC 8496 (P-Charge-Info).
    #
    # P-Charge-Info carries the identity of the party to be charged, as a SIP or
    # tel URI. The header is a private extension confined to a trust domain, and
    # the billing procedures themselves live outside this library.
    #
    # RFC 8496 Section 5.2.1 and 5.2.2 condition delivery on the role of the UA
    # that receives the message, so the role is a parameter here rather than
    # something the library infers.
    #
    # This module provides:
    # - {.charge_uri}         -- the parsed charge identity
    # - {.forwardable?}       -- whether the header may reach a recipient role
    # - {.insertable?}        -- whether an originating role may add the header
    # - {.strip}              -- removes the header from a header array
    #
    # @see https://tools.ietf.org/html/rfc8496 RFC 8496
    module ChargeInfoHelper
      extend self

      # Header field name, RFC 8496 Section 5.
      HEADER_NAME = "P-Charge-Info".freeze

      # RFC 8496 Section 5.2: the recipient roles the header may reach.
      GATEWAY_ROLES = %i[pstn_gateway application_server].freeze

      # Returns the charge identity carried by the header.
      #
      # @param message [RSIP::Message::SIPRequest, RSIP::Message::SIPResponse]
      # @return [RSIP::Message::SIPURI, nil] charge identity, nil when absent
      def charge_uri(message)
        value = message.headers_by_key(header_key).first&.parsed_value&.object
        value.is_a?(SIPURI) ? value : nil
      end

      # Returns true when the header may be sent to the given recipient role.
      #
      # RFC 8496 Section 5.2.1: the header MUST NOT be sent to an end-user UA.
      # RFC 8496 Section 5.2.2: a proxy MUST remove it before sending to a UA that
      # is not a PSTN gateway or application server, when the role is known. An
      # unknown role is therefore allowed through.
      #
      # @param recipient_role [Symbol, nil] +:end_user_ua+, +:pstn_gateway+,
      #   +:application_server+, or nil when the role is not known
      # @return [Boolean]
      def forwardable?(recipient_role)
        return true if recipient_role.nil?

        GATEWAY_ROLES.include?(recipient_role.to_sym)
      end

      # Returns true when the given originator role may add the header.
      #
      # RFC 8496 Section 5.2.1: an end-user UA originating a message SHOULD NOT
      # insert the header field, and a PSTN gateway or application server MAY.
      #
      # @param originator_role [Symbol, nil] role of the message sender
      # @return [Boolean]
      def insertable?(originator_role)
        return true if originator_role.nil?

        GATEWAY_ROLES.include?(originator_role.to_sym)
      end

      # Removes every P-Charge-Info header from a header array.
      #
      # @param headers_array [Array<RSIP::Message::Header::GenericHeader>] header
      #   array to mutate
      # @return [Array<RSIP::Message::Header::GenericHeader>] the same array
      def strip(headers_array)
        headers_array.reject! { |header| header.key.to_s.downcase == header_key }
        headers_array
      end

      private

      # @return [String] lowercase header field name used for lookup
      def header_key
        HEADER_NAME.downcase
      end
    end
  end
end
