module RSIP
  module Registration
    # Reads the header values a REGISTER response carries.
    #
    # The registration client accepts any object that answers to a
    # `headers_by_key` interface, so the reader duck-types the response instead
    # of demanding a concrete message class. That keeps the state machine usable
    # with stand-ins and with parsed messages alike.
    #
    # @see https://tools.ietf.org/html/rfc3261 RFC 3261 Section 10.2
    module ResponseReader
      module_function

      # The granted lifetime and whether the registrar tried to grant less than
      # the client's minimum.
      ExpiresHint = Struct.new(:value, :clamped)

      # Returns the header objects for a key, tolerating both interfaces the
      # codebase exposes: `headers_by_key(key)` and `headers_by_key` returning a
      # callable.
      #
      # @param response [Object] response carrying a headers_by_key interface
      # @param key [String] lowercase header field name
      # @return [Array<RSIP::Message::Header::GenericHeader>] empty on any failure
      def raw_headers(response, key)
        return [] unless response.respond_to?(:headers_by_key)

        method_obj = response.method(:headers_by_key)
        return response.headers_by_key(key) unless method_obj.arity.zero?

        headers = response.headers_by_key
        return headers.call(key) if headers.respond_to?(:call)

        response.headers_by_key(key)
      rescue StandardError
        []
      end

      # Returns the digest challenge value from a 401 or 407 response.
      #
      # RFC 3261 Section 22.1: a 401 carries WWW-Authenticate; RFC 3261
      # Section 22.3: a 407 carries Proxy-Authenticate.
      #
      # @param response [Object] response carrying a headers_by_key interface
      # @return [String] the challenge value, empty when neither header is present
      def challenge(response)
        www = raw_headers(response, "www-authenticate")
        proxy = raw_headers(response, "proxy-authenticate")
        header = www.first || proxy.first
        header ? header.value.to_s : ""
      end

      # Reads the Service-Route values from a response, preserving header order.
      #
      # RFC 3608 Section 5: Service-Route values are comma-separated Route
      # elements. RFC 3608 Section 6.1: the order of multiple header fields or
      # values is significant.
      #
      # @param response [Object] response carrying a headers_by_key interface
      # @return [Array<String>] route URI strings in order
      def service_route(response)
        raw_headers(response, "service-route").flat_map do |header|
          parsed = Message::Header::ServiceRouteHeader.parse_value(header.value.to_s)
          Array(parsed&.object).reject(&:empty?)
        end
      end

      # Returns the granted registration lifetime and whether it was clamped.
      #
      # RFC 3261 Section 10.2: a registrar grants a registration lifetime in the
      # Expires header field or as an expires parameter on Contact. A lifetime
      # below the client's minimum is raised to that minimum and reported, and a
      # lifetime of zero or less means the registration was removed.
      #
      # @param response [Object] response carrying a headers_by_key interface
      # @param default [Integer] lifetime to use when the response grants none
      # @param minimum [Integer] smallest lifetime the client accepts
      # @return [ExpiresHint] value and clamped flag
      def expires(response, default:, minimum:)
        value = nil
        raw_headers(response, "contact").each do |header|
          match = header.value.to_s.match(/;\s*expires\s*=\s*(\d+)/i)
          next unless match

          value = match[1].to_i
          break
        end

        header = raw_headers(response, "expires").first
        value = header.value.to_i if value.nil? && header
        value = default if value.nil?

        return ExpiresHint.new(0, false) if value <= 0
        return ExpiresHint.new(minimum, true) if value < minimum

        ExpiresHint.new(value, false)
      end

      # Returns the Expires value from the response, falling back when absent.
      #
      # RFC 3261 Section 10.2: a registrar grants a registration lifetime in the
      # Expires header field or as an expires parameter on Contact.
      #
      # @param response [Object] response carrying a headers_by_key interface
      # @param fallback [Integer] value to return when the response carries none
      # @return [Integer]
      def expires_hint(response, fallback)
        headers = raw_headers(response, "expires")
        return headers.first.value.to_i if headers.first

        fallback
      end
    end
  end
end
