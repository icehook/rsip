module RSIP
  module Message
    # Regex-based SIP message parser providing low-level parsing of request lines,
    # response lines, SIP URIs, address-of-record strings, and URI user parts.
    #
    # This module is mixed into other modules via `include Header` and uses
    # `extend self` for direct module-level method calls.
    #
    # @see RSIP::Message::SIPURI
    # @see RSIP::Message::Header
    module Parser
      include Header
      extend self

      # Characters allowed in mark productions (RFC 2396 Section 2.3).
      MARK = ['-', '_', '.', '!', '~', '*', '\'', '(', ')']
      # Unreserved characters: letters, digits, and mark characters.
      UNRESERVED = [*('a'..'z'), *('A'..'Z'), *(0..9)]
      # Reserved characters as defined by RFC 2396 Section 2.2.
      RESERVED = [';', '/', '?', ':', '@', '&', '=', '+', '$', ',']
      # User-unreserved characters for the SIP user part (RFC 3261 Section 25.1).
      USER_UNRESERVED = ['&', '=', '+', '$', ',', ';', '?', '/']
      # Matches an address-of-record: display-name <addr-spec> or bare addr-spec.
      URI_FROM_AOR_REGEXP = /((?:[\w\-.!%*_+`'~]+)(?:\s+[\w\-.!%*_+`'~]+)*|"[^"\\]*(?:\\.[^"\\]*)*")?\s*<\s*([^>]*)\s*>|((?:[^\s@"<]@)?[^\s]+)/
      # Matches a full SIP or tel URI with optional user, host, port, params, and headers.
      URI_REGEXP = /^(tel|sips?):(?:([^\s>:@]+)(?::([^\s@>]+))?@*)?([\w\-.]*)(?::(\d+))?((?:;[^\s=?>;]+(?:=[^\s?;]+)?)*)(\?([^\s&=>]+=[^\s&=>]+)(&[^\s&=>]+=[^\s&=>]+)*)?$/
      # Matches URI parameter segments (;key or ;key=value).
      PARAMS_REGEXP = /\s*;\s*([\w\-.!%*_+`'~]+)(?:\s*=\s*([\w\-.!%*_+`'~]+|"[^"\\]*(\\.[^"\\]*)*"))?/
      # Matches the user part of a SIP URI including optional parameters.
      USER_REGEXP = %r{^([&=+$,;?/]*[^&=+$,;?/]+)([&=+$,;?/a-zA-Z\d]*)}
      # Matches a SIP Request-Line: method SP Request-URI SP SIP-Version.
      REQUEST_LINE_REGEXP = %r{^([\w\-.!%*_+`'~]+)\s([^\s]+)\sSIP\s*/\s*(\d+\.\d+)}
      # Matches a SIP Status-Line: SIP-Version SP Status-Code SP Reason-Phrase.
      RESPONSE_LINE_REGEXP = %r{^SIP/(\d+\.\d+)\s+(\d+)\s*(.*)\s*$}
      # RFC 3261 Section 8.1.1: methods recognized in strict parsing mode.
      # @return [Array<String>]
      STRICT_REQUEST_METHODS = %w(INVITE ACK BYE CANCEL REGISTER OPTIONS PRACK NOTIFY MESSAGE SUBSCRIBE REFER UPDATE INFO PUBLISH).freeze
      # Transports accepted in strict URI parsing mode (RFC 3261 Section 18).
      # @return [Array<String>]
      STRICT_URI_TRANSPORTS = %w(udp tcp sctp tls).freeze

      # @return [Array<String>] mark characters
      def mark
        MARK
      end

      # @return [Array] unreserved characters (letters, digits, and mark)
      def unreserved
        UNRESERVED + mark
      end

      # @return [Array<String>] reserved characters
      def reserved
        RESERVED
      end

      # @return [Array<String>] user-unreserved characters
      def user_unreserved
        USER_UNRESERVED
      end

      # A reusable frozen empty-options sentinel shared across all hot-path parsing
      # methods.  Avoids allocating a new {HashWithIndifferentAccess} on every call
      # that passes no options (the common case).
      # @return [HashWithIndifferentAccess]
      EMPTY_OPTIONS = {}.with_indifferent_access.freeze

      # Parses a SIP Request-Line string into a heading hash.
      # In lenient mode any method is accepted. In strict mode only
      # {STRICT_REQUEST_METHODS} are accepted and the URI must be valid.
      #
      # RFC 3261 Section 7.1: A SIP request Request-Line is
      # "Method SP Request-URI SP SIP-Version CRLF".
      # RFC 3261 Section 8.1.1: The Request-URI MUST NOT contain angle brackets.
      #
      # @param data [String] Request-Line string (e.g., "INVITE sip:bob@example.com SIP/2.0")
      # @param options [Hash] parsing options
      # @option options [Boolean] :strict (false) validate method and URI strictly
      # @return [HashWithIndifferentAccess, nil] hash with `:method`, `:uri`, `:version` keys, or nil on failure
      def parse_request_line(data, options = {})
        options = (options.nil? || options.empty?) ? EMPTY_OPTIONS : options.with_indifferent_access
        m = data.match REQUEST_LINE_REGEXP if data

        return unless m

        if options[:strict]
          return unless STRICT_REQUEST_METHODS.include?(m[1])
        end

        uri = parse_uri(m[2], options)
        if options[:strict]
          return unless uri
        end

        { method: m[1], uri: uri, version: m[3] }.with_indifferent_access
      end

      # Parses a SIP Status-Line string into a heading hash.
      # In strict mode the status code must be in the 100-699 range.
      #
      # RFC 3261 Section 7.2: A SIP response Status-Line is
      # "SIP-Version SP Status-Code SP Reason-Phrase CRLF".
      # RFC 3261 Section 7.2: Status codes are three-digit integers in the range 100-699.
      #
      # @param data [String] Status-Line string (e.g., "SIP/2.0 200 OK")
      # @param options [Hash] parsing options
      # @option options [Boolean] :strict (false) validate status code range
      # @return [HashWithIndifferentAccess, nil] hash with `:version`, `:status`, `:reason` keys, or nil on failure
      def parse_response_line(data, options = {})
        options = (options.nil? || options.empty?) ? EMPTY_OPTIONS : options.with_indifferent_access
        m = data.match RESPONSE_LINE_REGEXP if data

        return unless m

        if options[:strict]
          status = m[2].to_i
          return unless status >= 100 && status <= 699
        end

        { version: m[1], status: m[2], reason: m[3] }.with_indifferent_access
      end

      # Extracts the raw URI string from an address-of-record value.
      # Handles both angle-bracket format (e.g., `"Display Name" <sip:user@host>`)
      # and bare URI format (e.g., `sip:user@host`).
      # Tolerates non-UTF-8 input by replacing invalid bytes.
      #
      # RFC 3261 Section 8.1.1.3: The Request-URI can appear as an addr-spec or name-addr.
      # RFC 3261 Section 20.10: The To header uses name-addr or addr-spec.
      # RFC 3261 Section 19.1.1: SIP URI syntax.
      #
      # @param data [String] raw address-of-record header value
      # @return [String, nil] extracted URI string, or nil when no match
      def parse_uri_from_address_of_record(data)
        return unless data

        normalized_data = data.to_s.encode('UTF-8', invalid: :replace, undef: :replace)
        m = normalized_data.match URI_FROM_AOR_REGEXP

        m[2] || m[3] if m
      end

      # Extracts and parses the URI from an address-of-record value.
      # Combines {#parse_uri_from_address_of_record} and {#parse_uri}.
      #
      # @param data [String] raw address-of-record header value
      # @return [SIPURI, nil] parsed URI, or nil when no URI is found
      def parse_address_of_record(data)
        s = parse_uri_from_address_of_record data

        parse_uri s if s
      end

      # Splits a parameter string on the {PARAMS_REGEXP} delimiter.
      # Used for splitting URI parameter segments.
      #
      # @param data [String] raw parameter string (e.g., ";lr;transport=tcp")
      # @param _params [Hash] unused; reserved for future use
      # @return [Array<String>, nil] split tokens, or nil when +data+ is nil
      def parse_params(data, _params = {})
        data.split(PARAMS_REGEXP) if data
      end

      # Parses the user part of a SIP URI into a {SIPURI::SIPUser} object.
      # Extracts the user string and any semicolon-separated parameters.
      #
      # @param data [String] raw user string (e.g., "+15551234567;rn=15555550000")
      # @return [SIPURI::SIPUser, nil] parsed user object, or nil when no match
      def parse_user(data)
        m = data.match USER_REGEXP if data

        return unless m

        SIPURI::SIPUser.new({ full: data, user: m[1], params: (if m[2] && !m[2].empty?
                                                                 Hash[m[2].scan(/([^;=]+)(=([^;=]+))?/).map! do |a|
                                                                   [a[0], a[2]]
                                                                 end]
                                                               end) })
      end

      # Parses a SIP or tel URI string into a {SIPURI} object.
      # Normalizes encoding, URL-decodes percent-encoded characters,
      # and tolerates non-UTF-8 input.
      # In strict mode, validates the transport parameter against {STRICT_URI_TRANSPORTS}.
      #
      # Performance: clean ASCII URIs that contain no `%` or `+` characters bypass
      # the three-step UTF-8 normalization pipeline, reducing string allocations to zero
      # for the common case.
      #
      # RFC 3261 Section 19.1: SIP and SIPS URI components:
      # "sip:user:password@host:port;uri-parameters?headers".
      # RFC 3966: tel URI for telephone numbers.
      # RFC 3261 Section 18.1: transport parameter must be "udp", "tcp", "sctp", or "tls"
      # in strict mode.
      #
      # @param s [String] raw SIP URI string
      # @param options [Hash] parsing options
      # @option options [Boolean] :strict (false) validate transport parameter
      # @return [SIPURI, nil] parsed URI, or nil when the string does not match {URI_REGEXP}
      def parse_uri(s = '', options = {})
        options = (options.nil? || options.empty?) ? EMPTY_OPTIONS : options.with_indifferent_access
        raw = s.to_s

        # Fast path: skip encoding normalization for clean ASCII URIs (the common case).
        # Non-ASCII, percent-encoded, or plus-encoded URIs still go through full normalization.
        if raw.ascii_only? && !raw.include?('%') && !raw.include?('+')
          normalized_uri = raw
        else
          normalized_uri = raw.encode('UTF-8', invalid: :replace, undef: :replace)
          normalized_uri = URI.decode_www_form_component(normalized_uri.gsub('+', '%2B'))
          normalized_uri = normalized_uri.encode('UTF-8', 'binary', invalid: :replace, undef: :replace)
        end

        m = normalized_uri.match URI_REGEXP

        return unless m

        params = (if m[6] && !m[6].empty?
                    Hash[m[6].scan(/([^;=]+)(=([^;=]+))?/).map! do |a|
                      [a[0], a[2]]
                    end]
                  end)

        # For tel: URIs, the regex puts all URI parameters into the user
        # part (because there is no @host).  Re-parse them as URI params.
        if m[1] == 'tel' && m[2] && m[2].include?(';')
          tel_user_part, *tel_raw_params = m[2].split(';')
          tel_params = {}
          tel_raw_params.each do |seg|
            k, v = seg.split('=', 2)
            tel_params[k] = v
          end

          merged_params = (params || {}).merge(tel_params)

          uri_attrs = {
            full: normalized_uri,
            schema: 'tel',
            user: parse_user(tel_user_part),
            password: nil,
            host: '',
            port: nil,
            params: merged_params,
            headers: nil
          }

          return TelURI.new(uri_attrs)
        end

        if options[:strict] && params && params['transport']
          return unless STRICT_URI_TRANSPORTS.include?(params['transport'].downcase)
        end

        uri_attrs = {
          full: normalized_uri,
          schema: m[1],
          user: parse_user(m[2]),
          password: m[3],
          host: m[4],
          port: m[5],
          params: params,
          headers: (Hash[m[7].scan(/[^&=]+=[^&=]+/).map! { |a| a.split('=') }] if m[7] && !m[7].empty?)
        }

        if m[1] == 'tel'
          TelURI.new(uri_attrs)
        else
          SIPURI.new(uri_attrs)
        end
      end

      # Returns all prefixes of +code+ as an ordered array of strings.
      # For example, `explode_string("123")` => `["1", "12", "123"]`.
      #
      # @param code [String] string to explode into prefix array
      # @return [Array<String>] all prefixes from length 1 to full length
      def explode_string(code)
        code.length.times.to_a.map! { |i| code[0, i + 1] }
      end

      # Converts a value into a {SIPURI} object.
      # Accepts nil, an existing SIPURI, a Hash of URI attributes, or a String.
      #
      # @param value [nil, SIPURI, Hash, String] URI value to convert
      # @return [SIPURI, nil] converted URI, or nil when +value+ is nil or unparseable
      def value_to_sip_uri(value)
        if !value
          nil
        elsif value.is_a?(SIPURI)
          value
        elsif value.is_a?(Hash)
          SIPURI.new(value)
        elsif value.is_a?(String)
          parse_uri(value)
        end
      end
    end
  end
end
