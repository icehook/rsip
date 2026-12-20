module RSIP
  module Message
    # Helpers for RFC 7044 (History-Info).
    #
    # RFC 7044 obsoletes RFC 4244 and defines the History-Info header field,
    # which records the Request-URI each hop of a request was retargeted to,
    # along with an index describing the forking and retargeting tree.
    #
    # This module reads the header field: the target URI, the index, and the
    # rc/mp/np parameters that point at the retargeted entry. Adding entries for
    # each hop and anonymizing them are procedures for the entity forwarding the
    # request, so they stay with the caller.
    #
    # This module provides:
    # - {.entries} -- structured hi-entries in header order
    #
    # @see https://tools.ietf.org/html/rfc7044 RFC 7044
    module HistoryInfoHelper
      extend self

      # Header field name, RFC 7044 Section 5.
      HEADER_NAME = "History-Info".freeze

      # RFC 7044 Section 5: hi-target-param = rc-param / mp-param / np-param,
      # each carrying the hi-index of the entry that was retargeted.
      TARGET_PARAMS = %w[rc mp np].freeze

      # RFC 7044 Section 5: index-val = number *("." number), where number is a
      # nonnegative integer without a leading zero unless it is zero itself.
      INDEX_VALUE_REGEXP = /\A(?:0|[1-9]\d*)(?:\.(?:0|[1-9]\d*))*\z/.freeze

      # Returns the History-Info entries in header order.
      #
      # RFC 7044 Section 5: each hi-entry carries a mandatory hi-targeted-to-uri,
      # a mandatory hi-index, and an optional rc, mp, or np parameter. Parameters
      # this implementation does not understand are ignored, as Section 5
      # requires of an implementation that does not understand an hi-extension.
      #
      # @param message [RSIP::Message::SIPRequest, RSIP::Message::SIPResponse]
      # @return [Array<Hash>] one Hash per entry with "uri", "index", "rc", "mp",
      #   and "np"; empty when the header field is absent
      def entries(message)
        header_entries(message).map { |entry| parse_entry(entry) }
      end

      private

      # @param message [RSIP::Message::SIPRequest, RSIP::Message::SIPResponse]
      # @return [Array<String>] raw hi-entry strings in header order
      def header_entries(message)
        message.headers_by_key(HEADER_NAME.downcase).flat_map { |header| Array(header.parsed_value&.object) }
      end

      # @param entry [String] one raw hi-entry
      # @return [Hash] "uri", "index", "rc", "mp", and "np"
      def parse_entry(entry)
        uri, params = Header.split_entry_params(entry)
        parsed = { "uri" => uri, "index" => nil }
        TARGET_PARAMS.each { |param| parsed[param] = nil }

        params.each do |key, value|
          name = key.to_s.downcase
          next unless name == "index" || TARGET_PARAMS.include?(name)
          next unless INDEX_VALUE_REGEXP.match?(value.to_s)

          parsed[name] = value
        end

        parsed
      end
    end
  end
end
