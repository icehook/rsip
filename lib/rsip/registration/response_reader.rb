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

      # The granted lifetime and whether it is below the client's preferred
      # minimum. A short grant is honored as granted; it is reported, never raised.
      ExpiresHint = Struct.new(:value, :short)

      # RFC 3261 Section 22.1 and Section 22.3: the header each challenge status uses.
      WWW_AUTHENTICATE = "www-authenticate".freeze
      PROXY_AUTHENTICATE = "proxy-authenticate".freeze

      # RFC 3261 Section 20.10: skip quoted text and name-addr URIs whole.
      CONTACT_EXPIRY_TOKEN = /
        "(?:\\.|[^"\\])*"       # quoted display name or parameter value
        | <[^>]*>              # bracketed URI
        | ;\s*expires\s*=\s*("(?:\\.|[^"\\])*"|[^;",]*(?=[;,]|\z)) # outer Contact parameter
      /ix.freeze

      # RFC 5627 Section 4.1: the +sip.instance identifier is a quoted string, and
      # a received value may or may not carry the inner angle brackets the ABNF
      # admits, so both shapes are read.
      INSTANCE_TOKEN = /;\s*\+sip\.instance\s*=\s*(?:"([^"]*)"|([^;,\s]+))/i.freeze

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

      # Returns the granted registration lifetime and whether it is short.
      #
      # RFC 3261 Section 10.2: a registrar grants a registration lifetime in the
      # Expires header field or as an expires parameter on Contact. The grant is
      # the registrar's decision, so it applies as granted even below the client's
      # preferred minimum; that case is reported so the caller can warn and
      # schedule the refresh inside the shorter lifetime. A lifetime of zero or
      # less means the registration was removed.
      #
      # @param response [Object] response carrying a headers_by_key interface
      # @param default [Integer] lifetime to use when the response grants none
      # @param minimum [Integer] smallest lifetime the client prefers
      # @return [ExpiresHint] value and short flag
      def expires(response, default:, minimum:)
        value = expires_hint(response, default)

        return ExpiresHint.new(0, false) if value <= 0

        ExpiresHint.new(value, value < minimum)
      end

      # Returns the Expires value from the response, falling back when absent.
      #
      # RFC 3261 Section 10.2: a registrar grants a registration lifetime in the
      # Expires header field or as an expires parameter on Contact.
      #
      # @param response [Object] response carrying a headers_by_key interface
      # @param fallback [Integer] value to return when the response carries none
      # @param contact [String, nil] the client's own Contact URI; when given, only
      #   that binding's expires parameter applies
      # @param sip_instance [String, nil] the client's own +sip.instance, used with
      #   +reg_id+ when +contact+ is not given
      # @param reg_id [Integer, nil] the client's own reg-id for that instance
      # @return [Integer]
      def expires_hint(response, fallback, contact: nil, sip_instance: nil, reg_id: nil)
        candidates = bindings(response)
        owned = if uri_identity(contact) || instance_identity(sip_instance)
                  select_binding(candidates, :contact => contact, :sip_instance => sip_instance, :reg_id => reg_id)
                else
                  candidates.find { |candidate| !candidate[:expires].nil? }
                end
        # RFC 3261 Section 10.2: with one binding listed and no identity to match,
        # that binding is the only one the lifetime can describe.
        owned ||= candidates.first if candidates.length == 1 && !candidates.first[:expires].nil?

        owned ? (owned[:expires] || fallback) : expires_header(response) || fallback
      end

      # @param candidates [Array<Hash>] parsed Contact values
      # @param contact [String, nil] the client's own Contact URI, which takes precedence
      # @param sip_instance [String, nil] the client's own +sip.instance
      # @param reg_id [Integer, nil] the client's own reg-id
      # @return [Hash, nil] the binding the client owns
      def select_binding(candidates, contact: nil, sip_instance: nil, reg_id: nil)
        wanted_uri = uri_identity(contact)
        wanted_instance = instance_identity(sip_instance)

        return candidates.find { |candidate| candidate[:uri] == wanted_uri } if wanted_uri

        owned = candidates.select { |candidate| candidate[:instance] == wanted_instance }
        return nil if owned.empty?

        return owned.first if reg_id.nil?

        owned.find { |candidate| candidate[:reg_id] == reg_id.to_s.strip }
      end

      # RFC 3261 Section 10.2: the expires parameter of the binding the client
      # owns. RFC 3261 Section 10.2.1.1: a 200 to a refresh may list the other
      # bindings the AOR holds, so a binding the client does not own never supplies
      # its lifetime. A malformed parameter is skipped, so the Expires header or
      # the fallback still applies.
      #
      # @param response [Object] response carrying a headers_by_key interface
      # @param contact [String, nil] the client's own Contact URI
      # @param sip_instance [String, nil] the client's own +sip.instance
      # @param reg_id [Integer, nil] the client's own reg-id
      # @param fallback [Integer, nil] lifetime to report when the owned binding
      #   omits one, since such a binding holds the registrar default
      # @return [Integer, nil] granted lifetime, nil when no owned binding exists
      def contact_expires(response, contact: nil, sip_instance: nil, reg_id: nil, fallback: nil)
        candidates = bindings(response)
        owned = if uri_identity(contact) || instance_identity(sip_instance)
                  select_binding(candidates, :contact => contact, :sip_instance => sip_instance, :reg_id => reg_id)
                else
                  candidates.find { |candidate| !candidate[:expires].nil? }
                end
        return nil if owned.nil?

        owned[:expires] || fallback
      end

      # RFC 3261 Section 20.19: the Expires header carries delta-seconds only.
      #
      # @param response [Object] response carrying a headers_by_key interface
      # @return [Integer, nil] granted lifetime, nil when absent or malformed
      def expires_header(response)
        header = raw_headers(response, "expires").first
        delta_seconds(header.value) if header
      end

      # RFC 3261 Section 10.2: parses every Contact value into the identity and
      # lifetime the client needs to recognize its own binding.
      #
      # @param response [Object] response carrying a headers_by_key interface
      # @return [Array<Hash>] one entry per Contact value, in response order
      def bindings(response)
        raw_headers(response, "contact").flat_map do |header|
          Message::Header.split_header_values(header.value).map { |entry| binding(entry) }
        end
      end

      # @param entry [String] one Contact value
      # @return [Hash] :uri, :instance, :reg_id, and :expires
      def binding(entry)
        text = entry.to_s.strip
        uri_text = text[/\A<([^>]*)>/, 1] || text.split(";", 2).first

        {
          :uri => uri_identity(uri_text),
          :instance => instance_identity(instance_param(text)),
          :reg_id => reg_id_param(text),
          :expires => entry_expires(text)
        }
      end

      # @param uri [RSIP::Message::SIPURI] parsed Contact URI
      # @return [String] comparison key per RFC 3261 Section 19.1.4
      def identity(uri)
        port = uri.port.to_i
        port = uri.schema.to_s.casecmp?("sips") ? 5061 : 5060 if port.zero?
        [uri.schema.to_s.downcase, (uri.user && uri.user.user).to_s, uri.host.to_s.downcase, port].join("|")
      end

      # @param text [String, nil] Contact URI or name-addr
      # @return [String, nil] comparison key, nil when the text holds no URI
      def uri_identity(text)
        candidate = text.to_s.strip
        candidate = candidate[/<([^>]*)>/, 1].to_s.strip if candidate.start_with?("\"")
        return nil if candidate.empty?

        parsed = Message::Parser.parse_uri(candidate)
        parsed ? identity(parsed) : nil
      end

      # @param value [String, nil] a +sip.instance value in any accepted shape
      # @return [String, nil] bare, lowercased identifier
      def instance_identity(value)
        text = value.to_s.strip
        return nil if text.empty?

        text = text.sub(/\A"/, "").sub(/"\z/, "").strip
        text = text.sub(/\A</, "").sub(/>\z/, "").strip
        text.downcase
      end

      # RFC 3261 Section 20.10: the parameter sits inside the bracketed URI for a
      # name-addr Contact, and in the unquoted parameter list otherwise.
      #
      # @param text [String] one Contact value
      # @return [String, nil] the +sip.instance parameter value
      def instance_param(text)
        matched = text.match(INSTANCE_TOKEN)
        matched && (matched[1] || matched[2])
      end

      # @param text [String] one Contact value
      # @return [String, nil] the reg-id parameter value
      def reg_id_param(text)
        matched = text.match(/;\s*reg-id\s*=\s*("([^"]*)"|([^;,\s]*))/i)
        matched && (matched[2] || matched[3])
      end

      # @param text [String] one Contact value
      # @return [Integer, nil] the outer expires parameter when well formed
      def entry_expires(text)
        text.scan(CONTACT_EXPIRY_TOKEN) do |(token)|
          next unless token

          value = delta_seconds(token)
          return value if value
        end
        nil
      end

      # @param text [String, nil] candidate delta-seconds token
      # @return [Integer, nil] the value when the whole token is digits, else nil
      def delta_seconds(text)
        text.to_s[/\A\s*(\d+)\s*\z/, 1]&.to_i
      end
    end
  end
end
