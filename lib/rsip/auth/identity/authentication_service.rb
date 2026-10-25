# frozen_string_literal: true

module RSIP
  module Auth
    module Identity
      # Signs SIP requests with PASSporT Identity headers (RFC 8224, RFC 8225, RFC 8588).
      #
      # Derives the calling-party identity from the SIP From header (or an explicit
      # override), derives the destination identity from the To header, builds and
      # signs a PASSporT token, wraps it in an Identity header, and returns a new
      # {SIPRequest} with all Identity-specific headers replaced.
      #
      # Telephone-number identities are canonicalized to digits-only for PASSporT
      # claims. SIP/SIPS URI identities are canonicalized per RFC 8224 URI
      # normalization (lowercase scheme/host, default-port removal). The original
      # request object is never mutated.
      #
      # @example Sign an INVITE with SHAKEN A attestation
      #   signed = RSIP::Auth::Identity::AuthenticationService.sign(
      #     invite_request,
      #     private_key_pem: ec_key_pem,
      #     certificate_url: "https://certs.example.com/cert.pem",
      #     profile: :shaken,
      #     attest: "A",
      #     origid: "550e8400-e29b-41d4-a716-446655440000"
      #   )
      class AuthenticationService
        # Signs a SIP request with a PASSporT Identity header.
        #
        # @param request [RSIP::Message::SIPRequest] the request to sign (not mutated)
        # @param private_key_pem [String] PEM-encoded P-256 EC private key
        # @param certificate_url [String] HTTPS x5u URL
        # @param identity [String, nil] override orig identity (derived from From when nil)
        # @param profile [Symbol, nil] :shaken or nil for base PASSporT
        # @param attest [String, nil] SHAKEN attestation (A/B/C), required for :shaken
        # @param origid [String, nil] SHAKEN origination UUID, required for :shaken
        # @param iat [Integer] issued-at epoch seconds
        # @return [RSIP::Message::SIPRequest] new request with Identity header
        # @raise [RSIP::SIPError] on missing/ambiguous From or To
        def self.sign(request, private_key_pem:, certificate_url:,
                      identity: nil, profile: nil,
                      attest: nil, origid: nil,
                      iat: Time.now.to_i)
          unless request.method && !request.method.empty?
            raise RSIP::SIPError, "Cannot sign: request has no method"
          end

          # Extract orig from From header or explicit identity override
          orig = identity || _extract_from_identity(request)
          dest = _extract_to_identity(request)

          # Build PASSporT token
          token = Passport.sign(
            orig: orig,
            dest: dest,
            private_key_pem: private_key_pem,
            x5u: certificate_url,
            iat: iat,
            profile: profile,
            attest: attest,
            origid: origid
          )

          # Build Identity header value
          ppt = [:shaken, "shaken"].include?(profile) ? "shaken" : nil
          header_value = HeaderValue.build(
            token: token,
            info: certificate_url,
            ppt: ppt
          )

          # Build new request replacing Identity headers (non-mutating)
          _build_signed_request(request, header_value)
        end

        private

        # Extracts originating identity from the From header.
        #
        # @param request [RSIP::Message::SIPRequest]
        # @return [String, Hash] telephone-number string or { "uri" => String }
        # @raise [RSIP::SIPError]
        def self._extract_from_identity(request)
          from_headers = request.headers_by_key("from")
          if from_headers.empty?
            raise RSIP::SIPError, "Cannot derive orig: missing From header"
          end

          from_value = from_headers.first
          _extract_uri_identity(from_value, "From")
        end

        # Extracts destination identity from the To header.
        #
        # @param request [RSIP::Message::SIPRequest]
        # @return [String, Hash] telephone-number string or { "uri" => String }
        # @raise [RSIP::SIPError]
        def self._extract_to_identity(request)
          to_headers = request.headers_by_key("to")
          if to_headers.empty?
            raise RSIP::SIPError, "Cannot derive dest: missing To header"
          end

          to_value = to_headers.first
          _extract_uri_identity(to_value, "To")
        end

        # Extracts a telephone number or SIP URI identity from a header.
        #
        # Handles both FromHeader and ToHeader parsed values. Returns a plain
        # string (digits-only TN) when the identity is a telephone number,
        # or a Hash with a single "uri" key for SIP/SIPS URI identities.
        #
        # Telephone numbers are detected by tel: scheme or a user part matching
        # \A\+?\d{3,}\z (optional leading + followed by at least 3 digits).
        #
        # @param header [RSIP::Message::Header::GenericHeader] From or To header
        # @param header_name [String] "From" or "To" for error messages
        # @return [String, Hash] PASSporT-compatible identity
        # @raise [RSIP::SIPError] on missing/unparseable URI
        def self._extract_uri_identity(header, header_name)
          parsed = header.parsed_value
          unless parsed
            raise RSIP::SIPError,
                  "Cannot derive identity from #{header_name}: unparseable value"
          end

          uris = parsed.to_sip_uris
          if uris.empty?
            raise RSIP::SIPError,
                  "Cannot derive identity from #{header_name}: no URI found"
          end

          uri = uris.first
          is_tel = uri.schema.to_s.downcase == "tel"

          # Extract the user/phone-number portion for TN detection
          user_str = if is_tel
                       uri.respond_to?(:phone_number) ? uri.phone_number : ""
                     else
                       uri.user&.user.to_s
                     end

          return _canonicalize_tn(user_str) if is_tel || user_str.match(/\A\+?\d{3,}\z/)

          { "uri" => _canonicalize_sip_uri(uri) }
        end

        # Canonicalizes a telephone number for PASSporT claims.
        #
        # Strips all non-digit characters including leading "+".
        #
        # @param raw_tn [String] raw telephone number
        # @return [String] digits-only canonical TN
        def self._canonicalize_tn(raw_tn)
          raw_tn.to_s.gsub(/[^\d]/, "")
        end

        # Canonicalizes a SIP/SIPS URI for PASSporT claims.
        #
        # RFC 8224 URI normalization:
        # - Lowercase scheme (sip/sips)
        # - Lowercase host
        # - Remove default port (5060 for sip, 5061 for sips)
        # - Include user part when present
        # - Exclude display name, header parameters, URI parameters
        #
        # @param uri [RSIP::Message::SIPURI] parsed SIP/SIPS URI
        # @return [String] canonical URI string for PASSporT "uri" claim
        def self._canonicalize_sip_uri(uri)
          scheme = uri.schema.to_s.downcase
          host = uri.host.to_s.downcase
          port = uri.port
          user_str = uri.user&.user.to_s

          default_port = scheme == "sips" ? 5061 : 5060
          port_str = port && port != default_port ? ":#{port}" : ""

          "#{scheme}:#{user_str}@#{host}#{port_str}"
        end

        # Builds a new SIP request with the Identity header replacing all existing
        # Identity headers.
        #
        # The original request object is never mutated. The returned request
        # preserves the original method, URI, version, headers (minus Identity),
        # and body. The Identity header is placed first in the header array per
        # RFC 8224 ordering recommendations.
        #
        # @param request [RSIP::Message::SIPRequest] original request (not mutated)
        # @param header_value [String] canonical Identity header value
        # @return [RSIP::Message::SIPRequest] new request with Identity header
        def self._build_signed_request(request, header_value)
          method = request.method
          uri = request.request_uri
          version = request.heading[:version] || "2.0"

          # Copy headers, removing any existing Identity headers
          new_headers = request.headers.reject do |h|
            h.key.to_s.downcase == "identity"
          end

          # Build Identity header with parsed value for structured access
          identity_header = RSIP::Message::Header::GenericHeader.new(
            "Identity", header_value
          )
          parsed = HeaderValue.parse(header_value)
          identity_header.parsed_value =
            RSIP::Message::Header::ParsedValue.new(parsed)
          identity_header.parsed = true

          new_headers.unshift(identity_header)

          body = request.body || ""

          RSIP::Message::SIPRequest.build(method, uri, version, new_headers, body)
        end

        private_class_method :_extract_from_identity, :_extract_to_identity,
                             :_extract_uri_identity, :_canonicalize_tn,
                             :_canonicalize_sip_uri, :_build_signed_request
      end
    end
  end
end
