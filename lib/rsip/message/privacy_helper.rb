module RSIP
  module Message
    # Helpers for RFC 3323 privacy handling in SIP requests.
    #
    # RFC 3323 Section 4.2 defines the Privacy header as a ";"-separated list of
    # priv-value tokens: "header", "session", "user", "none", "critical", or any
    # token. RFC 3325 Section 9.3 adds "id". A value of "none" explicitly requests
    # that no privacy service be applied.
    #
    #   Privacy-hdr  =  "Privacy" HCOLON priv-value *(";" priv-value)
    #
    # Note the separator: ";", not the "," most SIP list headers use. Reads tolerate
    # a comma as a sender error; writes always emit ";".
    #
    # This module provides:
    # - {.privacy_types} -- extracts normalized privacy-type tokens
    # - {.private?}      -- tests whether any privacy service is requested
    # - {.id_privacy?}   -- tests whether identity privacy was requested
    # - {.add_privacy}   -- appends a Privacy header to a header array
    #
    # @see https://tools.ietf.org/html/rfc3323 RFC 3323
    module PrivacyHelper
      extend self

      PRIVACY_HEADER_NAME = "Privacy".freeze
      NO_PRIVACY_TOKEN = "none".freeze

      # Returns the normalized privacy-type tokens from the Privacy header.
      #
      # RFC 3323 Section 4.2: Privacy-hdr = "Privacy" HCOLON priv-value *(";" priv-value).
      # The separator is ";", not the "," used by most SIP list headers. A comma is
      # tolerated as a sender error, so "id;critical" and "id, critical" both yield
      # two tokens.
      #
      # @param message [RSIP::Message::SIPRequest, RSIP::Message::SIPResponse]
      # @return [Array<String>] lowercase privacy-type tokens, or an empty array
      #   when the header is absent
      def privacy_types(message)
        headers = message.headers_by_key("privacy")
        return [] unless headers && !headers.empty?

        headers.each_with_object([]) do |header, tokens|
          Header.tokenize_privacy_values(header.value).each do |token|
            normalized = token.to_s.strip.downcase
            tokens << normalized unless normalized.empty?
          end
        end
      end

      # Returns true when the request asks for any privacy service.
      #
      # RFC 3323 Section 4.2: the "none" token indicates that no privacy
      # function is requested. When "none" is present, it overrides any privacy
      # interpretation for this helper.
      #
      # @param message [RSIP::Message::SIPRequest, RSIP::Message::SIPResponse]
      # @return [Boolean] true when at least one non-"none" privacy token is
      #   present and the header does not include "none"
      def private?(message)
        types = privacy_types(message)
        return false if types.empty? || types.include?(NO_PRIVACY_TOKEN)

        types.any? { |type| type != NO_PRIVACY_TOKEN }
      end

      # Returns true when identity privacy was requested.
      #
      # RFC 3323 Section 4.2: the "id" privacy type requests privacy for the
      # user's identity.
      #
      # @param message [RSIP::Message::SIPRequest, RSIP::Message::SIPResponse]
      # @return [Boolean] true when the Privacy header includes "id"
      def id_privacy?(message)
        privacy_types(message).include?("id")
      end

      # Appends a Privacy header to the supplied header array.
      #
      # RFC 3323 Section 4.2: a Privacy header carries one or more priv-value tokens
      # separated by ";", so that is what this emits (for example "id;critical").
      #
      # @param headers_array [Array<RSIP::Message::Header::GenericHeader>] header
      #   array to mutate
      # @param types [Array<String, Symbol>] one or more privacy-type tokens
      # @return [RSIP::Message::Header::GenericHeader] the appended header object
      def add_privacy(headers_array, *types)
        values = normalize_types(types).join(Header::PRIVACY_VALUE_SEPARATOR)
        header = Header.parse_line("#{PRIVACY_HEADER_NAME}: #{values}")
        headers_array << header
        header
      end

      private

      # Normalizes privacy-type inputs into lowercase strings.
      #
      # @param types [Array<Object>] raw privacy-type inputs
      # @return [Array<String>] normalized privacy-type tokens
      def normalize_types(types)
        Array(types).flatten.compact.map { |type| type.to_s.strip.downcase }.reject(&:empty?)
      end
    end
  end
end
