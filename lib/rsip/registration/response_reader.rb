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

      # RFC 3261 Section 22.1 and Section 22.3: the header each challenge status uses.
      WWW_AUTHENTICATE = "www-authenticate".freeze
      PROXY_AUTHENTICATE = "proxy-authenticate".freeze

      # RFC 3261 Section 20.10: skip quoted text and name-addr URIs whole.
      CONTACT_EXPIRY_TOKEN = /
        "(?:\\.|[^"\\])*"       # quoted display name or parameter value
        | <[^>]*>              # bracketed URI
        | ;\s*expires\s*=\s*("(?:\\.|[^"\\])*"|[^;",]*(?=[;,]|\z)) # outer Contact parameter
      /ix.freeze

      # Returns the header objects for a key, tolerating both interfaces the
      # codebase exposes: `headers_by_key(key)` and `headers_by_key` returning a
      # callable.
      #
      # @param response [Object] response carrying a headers_by_key interface
      # @param key [String] lowercase header field name
      # @return [Array<RSIP::Message::Header::GenericHeader>] empty when the
      #   interface is unusable
      def raw_headers(response, key)
        return [] unless response.respond_to?(:headers_by_key)
        return response.headers_by_key(key) unless response.method(:headers_by_key).arity.zero?

        accessor = response.headers_by_key
        return [] unless accessor.respond_to?(:call)

        accessor.call(key)
      end

      # Returns the digest challenge value from a 401 or 407 response.
      #
      # RFC 3261 Section 22.1: a 401 carries WWW-Authenticate; RFC 3261
      # Section 22.3: a 407 carries Proxy-Authenticate.
      #
      # The header a given status defines is tried first, and the other one is a
      # fallback for a responder that used the wrong field. Selection by status
      # matters when a message carries both.
      #
      # @param response [Object] response carrying a headers_by_key interface
      # @param status [Integer, nil] response status code, nil when unknown
      # @return [String] the challenge value, empty when neither header is present
      def challenge(response, status: nil)
        preferred, fallback = if status.to_i == 407
                                [PROXY_AUTHENTICATE, WWW_AUTHENTICATE]
                              else
                                [WWW_AUTHENTICATE, PROXY_AUTHENTICATE]
                              end
        header = raw_headers(response, preferred).first || raw_headers(response, fallback).first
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
        value = expires_hint(response, default)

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
        contact_expires(response) || expires_header(response) || fallback
      end

      # RFC 3261 Section 10.2: the first Contact expires parameter that is a
      # complete delta-seconds value. A malformed parameter is skipped, so
      # the Expires header or the default still applies.
      #
      # @param response [Object] response carrying a headers_by_key interface
      # @return [Integer, nil] granted lifetime, nil when no valid parameter exists
      def contact_expires(response)
        raw_headers(response, "contact").each do |header|
          header.value.to_s.scan(CONTACT_EXPIRY_TOKEN) do |(token)|
            next unless token

            value = delta_seconds(token)
            return value if value
          end
        end

        nil
      end

      # RFC 3261 Section 20.19: the Expires header carries delta-seconds only.
      #
      # @param response [Object] response carrying a headers_by_key interface
      # @return [Integer, nil] granted lifetime, nil when absent or malformed
      def expires_header(response)
        header = raw_headers(response, "expires").first
        delta_seconds(header.value) if header
      end

      # @param text [String, nil] candidate delta-seconds token
      # @return [Integer, nil] the value when the whole token is digits, else nil
      def delta_seconds(text)
        text.to_s[/\A\s*(\d+)\s*\z/, 1]&.to_i
      end
    end
  end
end
