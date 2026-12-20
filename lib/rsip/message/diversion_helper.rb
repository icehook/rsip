module RSIP
  module Message
    # Helpers for RFC 5806 (Diversion Indication in SIP).
    #
    # The Diversion header records the Request-URI a call was diverted from,
    # plus the reason and the diversion count. RFC 5806 is Historic, but the
    # header remains widely deployed on PBXs and carrier trunks.
    #
    # This module provides:
    # - {.entries}        -- structured diversions in header order
    # - {.add_diversion}  -- appends a Diversion header for one diversion
    #
    # RFC 5806 Section 3.1 forbids changing Diversion headers that were already
    # present in a forwarded request or response, so forwarding stays with the
    # caller.
    #
    # @see https://tools.ietf.org/html/rfc5806 RFC 5806
    module DiversionHelper
      extend self

      # Header field name, RFC 5806 Section 4.
      HEADER_NAME = "Diversion".freeze

      # RFC 5806 Section 4: diversion-params.
      PARAM_KEYS = %w[reason counter limit privacy screen].freeze

      # RFC 5806 Section 4: diversion-counter and diversion-limit are 1*2DIGIT.
      COUNTER_KEYS = %w[counter limit].freeze
      COUNTER_REGEXP = /\A\d{1,2}\z/.freeze

      # Returns the Diversion entries in header order.
      #
      # RFC 5806 Section 3.1: each entry carries the Request-URI from before the
      # diversion. RFC 5806 Section 4 adds reason, counter, limit, privacy, and
      # screen parameters; diversion-extension parameters are left in the raw
      # header value for the caller.
      #
      # @param message [RSIP::Message::SIPRequest, RSIP::Message::SIPResponse]
      # @return [Array<Hash>] one Hash per entry with "uri", "reason", "counter",
      #   "limit", "privacy", and "screen"; empty when the header is absent
      def entries(message)
        header_entries(message).map { |entry| parse_entry(entry) }
      end

      # Appends a Diversion header to the supplied header array.
      #
      # RFC 5806 Section 3.1: the header MUST contain the Request-URI of the
      # request prior to the diversion and SHOULD carry the reason. RFC 5806
      # Section 4: counter and limit are 1*2DIGIT.
      #
      # @param headers_array [Array<RSIP::Message::Header::GenericHeader>] header
      #   array to mutate
      # @param uri [String] Request-URI the call was diverted from
      # @param reason [String, nil] reason token (for example "user-busy")
      # @param counter [Integer] diversion counter, 1 to 99
      # @param limit [Integer, nil] diversion limit, 1 to 99
      # @param privacy [String, nil] "full", "name", "uri", or "off"
      # @param screen [String, nil] "yes", "no", or another token
      # @return [RSIP::Message::Header::GenericHeader] the appended header object
      def add_diversion(headers_array, uri, reason: nil, counter: 1, limit: nil, privacy: nil, screen: nil)
        params = []
        params << "reason=#{reason}" if reason
        params << "counter=#{diversion_number('counter', counter)}"
        params << "limit=#{diversion_number('limit', limit)}" if limit
        params << "privacy=#{privacy}" if privacy
        params << "screen=#{screen}" if screen

        param_string = params.join(";")
        header = Header.parse_line("#{HEADER_NAME}: <#{uri}>;#{param_string}")
        headers_array << header
        header
      end

      private

      # @param message [RSIP::Message::SIPRequest, RSIP::Message::SIPResponse]
      # @return [Array<String>] raw diversion strings in header order
      def header_entries(message)
        message.headers_by_key(HEADER_NAME.downcase).flat_map { |header| Array(header.parsed_value&.object) }
      end

      # RFC 5806 Section 4: diversion-counter and diversion-limit are 1*2DIGIT.
      #
      # @param name [String] parameter name, used in the error message
      # @param value [Object] parameter value
      # @return [String] the value as text
      # @raise [ArgumentError] when the value does not match 1*2DIGIT
      def diversion_number(name, value)
        text = value.to_s
        raise ArgumentError, "#{name} must be a 1*2DIGIT value" unless COUNTER_REGEXP.match?(text)

        text
      end

      # @param entry [String] one raw diversion value
      # @return [Hash] "uri", "reason", "counter", "limit", "privacy", "screen"
      def parse_entry(entry)
        uri, params = Header.split_entry_params(entry)
        parsed = { "uri" => uri }
        PARAM_KEYS.each { |key| parsed[key] = nil }

        params.each do |key, value|
          name = key.to_s.downcase
          next unless PARAM_KEYS.include?(name)

          parsed[name] = if COUNTER_KEYS.include?(name)
                           COUNTER_REGEXP.match?(value.to_s) ? value.to_i : nil
                         else
                           value
                         end
        end

        parsed
      end
    end
  end
end
