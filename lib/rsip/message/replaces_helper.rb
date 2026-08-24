module RSIP
  module Message
    # Helpers for RFC 3891 Replaces header handling.
    #
    # RFC 3891 Section 6 defines the Replaces header for targeting an existing
    # dialog using a Call-ID and the remote/local tags. It is commonly used for
    # attended transfer and call pickup flows.
    #
    # This module provides:
    # - {.replaces_params}        -- extracts dialog identifiers from Replaces
    # - {.has_replaces?}          -- tests whether a request carries Replaces
    # - {.build_replaces_value}   -- formats a Replaces header value
    # - {.add_replaces}           -- appends a Replaces header to a header array
    #
    # @see https://tools.ietf.org/html/rfc3891 RFC 3891
    module ReplacesHelper
      extend self

      REPLACES_HEADER_NAME = "Replaces".freeze
      TO_TAG_PARAM = "to-tag".freeze
      FROM_TAG_PARAM = "from-tag".freeze
      EARLY_ONLY_PARAM = "early-only".freeze

      # Parses the Replaces header into a normalized parameter hash.
      #
      # RFC 3891 Section 6: the header value contains the dialog Call-ID
      # followed by parameters such as to-tag, from-tag, and optional
      # early-only.
      #
      # @param request [RSIP::Message::SIPRequest]
      # @return [Hash, nil] a Hash with "call_id", "to_tag", "from_tag", and
      #   "early_only" keys, or nil when the header is absent
      def replaces_params(request)
        header = request.headers_by_key("replaces").first
        return nil unless header

        parse_replaces_value(header.value)
      end

      # Returns true when the request includes a Replaces header.
      #
      # RFC 3891 Section 6: Replaces is carried as a request header in the new
      # INVITE that targets an existing dialog.
      #
      # @param request [RSIP::Message::SIPRequest]
      # @return [Boolean]
      def has_replaces?(request)
        headers = request.headers_by_key("replaces")
        headers && !headers.empty?
      end

      # Builds a formatted Replaces header value string.
      #
      # RFC 3891 Section 6: the header uses the dialog Call-ID followed by
      # ;to-tag and ;from-tag parameters, with optional ;early-only.
      #
      # @param call_id [String] dialog Call-ID to replace
      # @param to_tag [String] remote dialog tag
      # @param from_tag [String] local dialog tag
      # @param early_only [Boolean] whether to restrict matching to early dialogs
      # @return [String] the formatted Replaces header value
      def build_replaces_value(call_id, to_tag:, from_tag:, early_only: false)
        value = "#{call_id};#{TO_TAG_PARAM}=#{to_tag};#{FROM_TAG_PARAM}=#{from_tag}"
        value += ";#{EARLY_ONLY_PARAM}" if early_only
        value
      end

      # Appends a Replaces header to the supplied header array.
      #
      # RFC 3891 Section 6: a UAC includes Replaces in the INVITE that is meant
      # to replace an existing dialog.
      #
      # @param headers_array [Array<RSIP::Message::Header::GenericHeader>] header
      #   array to mutate
      # @param call_id [String] dialog Call-ID to replace
      # @param to_tag [String] remote dialog tag
      # @param from_tag [String] local dialog tag
      # @param early_only [Boolean] whether to append ;early-only
      # @return [RSIP::Message::Header::GenericHeader] the appended header object
      def add_replaces(headers_array, call_id, to_tag:, from_tag:, early_only: false)
        header = Header.parse_line("#{REPLACES_HEADER_NAME}: #{build_replaces_value(call_id, :to_tag => to_tag, :from_tag => from_tag, :early_only => early_only)}")
        headers_array << header
        header
      end

      private

      # Parses a raw Replaces header value into a hash.
      #
      # @param value [String, nil] raw Replaces header value
      # @return [Hash] normalized dialog match parameters
      def parse_replaces_value(value)
        segments = value.to_s.split(/\s*;\s*/)
        call_id = segments.shift.to_s.strip
        params = {
          "call_id" => call_id,
          "to_tag" => nil,
          "from_tag" => nil,
          "early_only" => false
        }

        segments.each do |segment|
          key, param_value = segment.split("=", 2)
          normalized_key = key.to_s.strip.downcase

          case normalized_key
          when TO_TAG_PARAM
            params["to_tag"] = param_value.to_s.strip
          when FROM_TAG_PARAM
            params["from_tag"] = param_value.to_s.strip
          when EARLY_ONLY_PARAM
            params["early_only"] = true
          end
        end

        params
      end
    end
  end
end
