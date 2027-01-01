module RSIP
  module Message
    # Applies RFC 3323 privacy functions to a SIP message.
    #
    # RFC 3323 defines a "privacy service" role: a network intermediary that
    # supplies privacy functions a user agent cannot provide itself. The levels
    # requested are carried in the Privacy header; this module applies the ones
    # that are a pure message transformation and reports the rest.
    #
    # Stateful parts of the role (restoring stripped Via, Record-Route, and
    # Contact values on later messages in the dialog) stay with the caller.
    #
    # @see https://tools.ietf.org/html/rfc3323 RFC 3323
    module PrivacyService
      extend self

      # RFC 3323 Section 4.2: header field name and priv-values.
      PRIVACY_HEADER = "Privacy".freeze
      NONE = "none".freeze
      CRITICAL = "critical".freeze
      HEADER_LEVEL = "header".freeze

      # RFC 3323 Section 5: the option tag a request carries when it asks for a
      # privacy service.
      PROXY_REQUIRE_HEADER = "Proxy-Require".freeze
      PRIVACY_OPTION_TAG = "privacy".freeze

      # RFC 3323 Section 5: a privacy service MUST implement 'none' and
      # 'critical'. Header privacy is the level that is purely a transformation.
      DEFAULT_SUPPORTED = [NONE, CRITICAL, HEADER_LEVEL].freeze

      # Applies the requested privacy functions and returns a sanitized copy of
      # the message.
      #
      # RFC 3323 Section 5: when the Privacy header carries 'none', the service
      # MUST NOT perform any privacy function and MUST NOT remove or modify the
      # Privacy header. When 'critical' is present and a requested level is not
      # supported, the service MUST fail the request rather than process it.
      #
      # RFC 3323 Section 5.1: header privacy strips the Via and Record-Route
      # header fields added before the service, adds the service's own Via, and
      # replaces the Contact value with a URI that dereferences to the service.
      #
      # The input message is never modified. "message" in the result is a rebuilt
      # message carrying the sanitized headers, so the object a caller sends is
      # the object the service produced. SIPRequest#serialize replays the bytes
      # captured at parse time, which is why a rebuilt object is required.
      #
      # @param message [RSIP::Message::SIPRequest, RSIP::Message::SIPResponse]
      #   message to sanitize
      # @param contact_uri [String] URI the service exposes in place of the
      #   originator's Contact value
      # @param supported [Array<String>] privacy levels this service implements
      # @param via [String, nil] the service's own Via value, without the prefix;
      #   nil keeps the first Via so the request still carries one
      # RFC 3261 Section 7.3.3: header field names are case-insensitive, and
      # Section 20: a compact form names the same field, so "v" is the Via header
      # and "m" is Contact wherever those fields are inspected.
      #
      # @return [Hash] "message" (the sanitized copy), "applied" levels,
      #   "deferred" levels (supported but not performed here), "unsupported"
      #   levels, and "failed", which is true when 'critical' was requested and a
      #   level is unsupported; on failure "message" is the input message,
      #   unchanged
      def apply(message, contact_uri:, supported: DEFAULT_SUPPORTED, via: nil)
        headers_array = copy_headers(message.headers)
        values = privacy_values(headers_array)
        critical = values.delete(CRITICAL)
        # RFC 3323 Section 4.2: 'none' cannot be combined with another priv-value,
        # so only a list that carries nothing but 'none' short-circuits; 'none'
        # anywhere in a malformed list still reaches the critical check below.
        if !values.empty? && (values - [NONE]).empty?
          return { "message" => message, "applied" => [], "deferred" => [], "unsupported" => [],
                   "failed" => false }
        end

        requested = values
        unsupported = (requested - Array(supported)).reject { |level| level == NONE }
        if critical && !unsupported.empty?
          return { "message" => message, "applied" => [], "deferred" => [],
                   "unsupported" => unsupported, "failed" => true }
        end

        applied = requested & Array(supported) & [HEADER_LEVEL]
        unless applied.empty?
          apply_header_privacy(headers_array, contact_uri, via, !message.is_a?(SIPResponse))
          applied.each { |level| remove_level(headers_array, level) }
        end

        # A level this service declares support for but cannot perform stays in
        # the header, so the caller has to know it was neither applied nor
        # rejected. Reporting it keeps the three outcomes distinct.
        deferred = (requested & Array(supported)) - applied

        { "message" => rebuild_message(message, headers_array), "applied" => applied,
          "deferred" => deferred, "unsupported" => unsupported, "failed" => false }
      end

      private

      # Copies the header array so the input message is never modified.
      #
      # @param headers_array [Array<RSIP::Message::Header::GenericHeader>]
      # @return [Array<RSIP::Message::Header::GenericHeader>] independent headers
      def copy_headers(headers_array)
        Array(headers_array).map { |header| Header.parse_line(header.serialize) }
      end

      # Rebuilds the sanitized message from its start line, headers, and body.
      #
      # RFC 3323 Section 5.1: only a request has its Via rewritten, so a response
      # keeps the routing headers it arrived with while its Contact is replaced.
      #
      # @param message [RSIP::Message::SIPRequest, RSIP::Message::SIPResponse]
      # @param headers_array [Array<RSIP::Message::Header::GenericHeader>]
      # @return [RSIP::Message::SIPRequest, RSIP::Message::SIPResponse]
      def rebuild_message(message, headers_array)
        unless message.is_a?(SIPResponse)
          return SIPRequest.build(message.method, message.request_uri,
                                  message.heading[:version] || "2.0", headers_array, message.body)
        end

        version = message.version || "2.0"
        top = "SIP/#{version} #{message.status_code} #{message.reason}"
        data = ([top] + headers_array.map(&:serialize)).join("\r\n") << "\r\n\r\n" << message.body.to_s
        Message.parse(data)
      end

      # Rewrites the routing headers and the Contact value in place.
      #
      # RFC 3323 Section 5.1: the first Via becomes the service's own Via, later
      # Via values and every Record-Route are dropped, and the Contact value is
      # replaced by the service URI.
      #
      # @param headers_array [Array<RSIP::Message::Header::GenericHeader>]
      # @param contact_uri [String]
      # @param via [String, nil]
      # @param request [Boolean]
      # @return [void]
      def apply_header_privacy(headers_array, contact_uri, via, request)
        rebuilt = []
        contact_done = false
        via_done = false

        headers_array.each do |header|
          case Header.canonical_name(header.key)
          when "record-route"
            rebuilt << header unless request
          when "via"
            if request
              rebuilt << via_header(header, via) unless via_done
              via_done = true
            else
              rebuilt << header
            end
          when "contact"
            unless contact_done
              rebuilt << Header.parse_line("Contact: <#{contact_uri}>")
              contact_done = true
            end
          else
            rebuilt << header
          end
        end

        rebuilt.unshift(Header.parse_line("Via: #{via}")) if request && via && !via_done
        headers_array.replace(rebuilt)
      end

      # Returns the Via header that takes the place of the first one.
      #
      # RFC 3323 Section 5.1 has the service add its own Via. When it supplies
      # none, the first Via stays, so the request still carries one and remains
      # answerable.
      #
      # @param header [RSIP::Message::Header::GenericHeader] the first Via header
      # @param via [String, nil] the service's own Via value, without the prefix
      # @return [RSIP::Message::Header::GenericHeader] the replacement or the original
      def via_header(header, via)
        return header unless via

        Header.parse_line("Via: #{via}")
      end

      # Removes one performed level from the Privacy header.
      #
      # RFC 3323 Section 5: the performed level is removed so a later service does
      # not repeat it, and the whole header is removed once no non-critical value
      # remains. Removing the header from a request also removes the 'privacy'
      # option tag from Proxy-Require.
      #
      # @param headers_array [Array<RSIP::Message::Header::GenericHeader>]
      # @param level [String] the priv-value that was performed
      # @return [void]
      def remove_level(headers_array, level)
        headers_array.reject! do |header|
          next false unless Header.canonical_name(header.key) == PRIVACY_HEADER.downcase

          remaining = Header.tokenize_privacy_values(header.value).map(&:downcase) - [level]
          if (remaining - [CRITICAL]).empty?
            strip_privacy_option_tag(headers_array)
            true
          else
            header.value = remaining.join(";")
            false
          end
        end
      end

      # Removes the 'privacy' option tag from Proxy-Require.
      #
      # @param headers_array [Array<RSIP::Message::Header::GenericHeader>]
      # @return [void]
      def strip_privacy_option_tag(headers_array)
        proxy_require = headers_array.find { |header| header.key.to_s.downcase == PROXY_REQUIRE_HEADER.downcase }
        return unless proxy_require

        remaining = proxy_require.value.to_s.split(/\s*,\s*/).reject do |value|
          value.strip.empty? || value.strip.downcase == PRIVACY_OPTION_TAG
        end

        if remaining.empty?
          headers_array.delete(proxy_require)
        else
          proxy_require.value = remaining.join(", ")
        end
      end

      # @param headers_array [Array<RSIP::Message::Header::GenericHeader>]
      # @return [Array<String>] lowercase priv-values from every Privacy header, in
      #   document order, empty when the header is absent
      def privacy_values(headers_array)
        headers_array.each_with_object([]) do |header, values|
          next unless Header.canonical_name(header.key) == PRIVACY_HEADER.downcase

          Header.tokenize_privacy_values(header.value).each { |value| values << value.downcase }
        end
      end
    end
  end
end
