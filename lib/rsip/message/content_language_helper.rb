module RSIP
  module Message
    # Helpers for RFC 3066 language tags carried by Content-Language.
    #
    # RFC 3066 Section 2.1 defines the grammar:
    #
    #   Language-Tag   = Primary-subtag *( "-" Subtag )
    #   Primary-subtag = 1*8ALPHA
    #   Subtag         = 1*8(ALPHA / DIGIT)
    #
    # RFC 3261 Section 25 states a narrower language-tag (subtag = 1*8ALPHA), but
    # its Section 20.13 defers to the HTTP language-tag definition that RFC 3066
    # supplies. Tags such as "es-419" are legal under RFC 3066 and appear in the
    # field, so this module validates with the RFC 3066 grammar and reports tags
    # instead of rejecting them, which suits the lenient parse contract.
    #
    # This module provides:
    # - {.tags}         -- every language tag in header order, as sent
    # - {.valid_tags}   -- the tags that satisfy the grammar
    # - {.invalid_tags} -- the tags that do not
    #
    # @see https://tools.ietf.org/html/rfc3066 RFC 3066
    module ContentLanguageHelper
      extend self

      HEADER_NAME = "Content-Language".freeze

      # RFC 3066 Section 2.1: Primary-subtag = 1*8ALPHA,
      # Subtag = 1*8(ALPHA / DIGIT).
      TAG_REGEXP = /\A[A-Za-z]{1,8}(?:-[A-Za-z0-9]{1,8})*\z/.freeze

      # Returns the language tags in header order, as sent.
      #
      # @param message [RSIP::Message::SIPRequest, RSIP::Message::SIPResponse]
      # @return [Array<String>] language tags, empty when the header is absent
      def tags(message)
        message.headers_by_key(HEADER_NAME.downcase).flat_map { |header| split_tags(header) }
      end

      # Returns the tags that satisfy the RFC 3066 grammar.
      #
      # @param message [RSIP::Message::SIPRequest, RSIP::Message::SIPResponse]
      # @return [Array<String>] well-formed tags
      def valid_tags(message)
        tags(message).select { |tag| TAG_REGEXP.match?(tag) }
      end

      # Returns the tags that break the RFC 3066 grammar.
      #
      # @param message [RSIP::Message::SIPRequest, RSIP::Message::SIPResponse]
      # @return [Array<String>] malformed tags
      def invalid_tags(message)
        tags(message).reject { |tag| TAG_REGEXP.match?(tag) }
      end

      private

      # @param header [RSIP::Message::Header::GenericHeader] one header line
      # @return [Array<String>] non-empty tags carried by that line
      def split_tags(header)
        header.value.to_s.split(/\s*,\s*/).map(&:strip).reject(&:empty?)
      end
    end
  end
end
