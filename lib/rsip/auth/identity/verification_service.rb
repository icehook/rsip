# frozen_string_literal: true

module RSIP
  module Auth
    module Identity
      # Verifies the Identity header on a SIP request.
      #
      # This service deliberately performs no credential retrieval. Callers that
      # have a certificate chain and trust policy may provide them; the optional
      # Agent-tier service is responsible for obtaining those inputs.
      class VerificationService
        # Verifies a SIP request Identity header and its PASSporT claims.
        #
        # @param request [RSIP::Message::SIPRequest] request to verify
        # @param certificate_chain_pem [String, nil] leaf-first PEM chain
        # @param trust_store [OpenSSL::X509::Store, Array<String>, nil] trust anchors
        # @param now [Integer] current epoch seconds
        # @param iat_leeway [Integer] accepted iat skew in seconds
        # @param revocation [RevocationStatus, nil] caller-supplied status
        # @param authorization [Proc, nil] SPC authorization callable
        # @return [VerificationResult]
        def self.verify(request, certificate_chain_pem: nil,
                        trust_store: nil, now: Time.now.to_i,
                        iat_leeway: 60, revocation: nil,
                        authorization: nil)
          identity_headers = request.headers_by_key("identity")
          if identity_headers.empty?
            return VerificationResult.new(
              valid: false,
              code: "missing_identity",
              message: "No Identity header present",
              status_code: 428
            )
          end

          if identity_headers.length > 1
            return VerificationResult.new(
              valid: false,
              code: "invalid_identity_header",
              message: "Multiple Identity headers not supported",
              status_code: 438
            )
          end

          identity_value = identity_headers.first.value.to_s
          parsed = HeaderValue.parse(identity_value)
          unless parsed["valid"]
            return VerificationResult.new(
              valid: false,
              code: "invalid_identity_header",
              message: Array(parsed["errors"]).join("; "),
              status_code: 438
            )
          end

          token = parsed["token"]
          params = parsed["params"] || {}

          decoded = Passport.decode(token)
          return decoded unless decoded.valid

          header = decoded.header
          payload = decoded.payload

          id_alg = params["alg"]
          passport_alg = header["alg"]
          unless id_alg == passport_alg
            return VerificationResult.new(
              valid: false,
              code: "invalid_identity_header",
              message: "Identity alg (#{id_alg}) does not match PASSporT alg " \
                       "(#{passport_alg})",
              status_code: 438
            )
          end

          id_ppt = params["ppt"]
          passport_ppt = header["ppt"]
          unless id_ppt == passport_ppt
            return VerificationResult.new(
              valid: false,
              code: "invalid_identity_header",
              message: "Identity ppt (#{id_ppt}) does not match PASSporT ppt " \
                       "(#{passport_ppt})",
              status_code: 438
            )
          end

          id_info = params["info"]
          passport_x5u = header["x5u"]
          unless id_info == passport_x5u || id_info == "<#{passport_x5u}>"
            return VerificationResult.new(
              valid: false,
              code: "bad_identity_info",
              message: "Identity info does not match PASSporT x5u",
              status_code: 436
            )
          end

          profile = header["ppt"] == "shaken" ? :shaken : nil
          # Claim/freshness pre-check only: the signature is verified against
          # the validated certificate key after chain validation below.  The
          # pre-check uses decode + explicit iat validation because
          # Passport.verify now always requires (and checks) a signature.
          iat_result = Passport._validate_claims(
            Passport.decode(token),
            now: now,
            iat_leeway: iat_leeway
          )
          unless iat_result.valid
            return VerificationResult.new(
              valid: false,
              code: iat_result.code,
              message: iat_result.message,
              status_code: 438
            )
          end

          from_identity = _extract_orig_identity(request)
          unless from_identity
            return VerificationResult.new(
              valid: false,
              code: "invalid_identity_header",
              message: "Cannot determine From identity",
              status_code: 438
            )
          end

          to_identity = _extract_dest_identity(request)
          unless to_identity
            return VerificationResult.new(
              valid: false,
              code: "invalid_identity_header",
              message: "Cannot determine To identity",
              status_code: 438
            )
          end

          unless _identity_matches?(from_identity, payload["orig"])
            return VerificationResult.new(
              valid: false,
              code: "orig_mismatch",
              message: "From identity does not match PASSporT orig",
              status_code: 438
            )
          end

          unless _dest_matches?(to_identity, payload["dest"])
            return VerificationResult.new(
              valid: false,
              code: "dest_mismatch",
              message: "To identity does not match PASSporT dest",
              status_code: 438
            )
          end

          # Require certificate chain and trust store for signature verification
          unless certificate_chain_pem && !certificate_chain_pem.to_s.strip.empty? &&
                 trust_store
            return VerificationResult.new(
              valid: false,
              code: "bad_identity_info",
              message: "Certificate chain and trust store are required for verification",
              status_code: 436
            )
          end

          # Extract leaf public key and verify the PASSporT signature FIRST:
          # the certificate/authorization stage may invoke caller-supplied
          # SPC callbacks, which must never fire for a token that has not
          # yet proven possession of the certificate's private key.
          leaf_cert = _parse_leaf_cert(certificate_chain_pem)
          return _cert_error unless leaf_cert

          sig_result = Passport.verify(
            token: token,
            public_key: leaf_cert.public_key,
            now: now,
            iat_leeway: iat_leeway,
            profile: :auto
          )
          return sig_result unless sig_result.valid

          # Validate certificate chain and authorization only after the
          # token is cryptographically authenticated.
          cert_result = CertificateValidator.validate(
            chain_pem: certificate_chain_pem,
            trust_store: trust_store,
            identity: from_identity,
            now: now,
            revocation: revocation,
            authorization: authorization
          )
          return cert_result unless cert_result.valid

          VerificationResult.verified(
            header: header,
            payload: payload,
            profile: profile
          )
        rescue StandardError => e
          VerificationResult.new(
            valid: false,
            code: "invalid_identity_header",
            message: e.message,
            status_code: 438
          )
        end

        # Parses the leaf certificate from a PEM chain.
        def self._parse_leaf_cert(chain_pem)
          blocks = chain_pem.to_s.scan(
            /-----BEGIN CERTIFICATE-----.*?-----END CERTIFICATE-----/m
          )
          return nil if blocks.empty?

          OpenSSL::X509::Certificate.new(blocks.first)
        rescue StandardError
          nil
        end

        # Returns a 436 Bad Identity-Info result for certificate parsing failure.
        def self._cert_error
          VerificationResult.new(
            valid: false,
            code: "bad_identity_info",
            message: "Cannot extract leaf certificate from chain",
            status_code: 436
          )
        end

        private_class_method :_parse_leaf_cert, :_cert_error

        def self._extract_orig_identity(request)
          _extract_identity(request, "from")
        end

        def self._extract_dest_identity(request)
          _extract_identity(request, "to")
        end

        def self._extract_identity(request, header_name)
          headers = request.headers_by_key(header_name)
          return nil unless headers.length == 1

          _identity_from_header(headers.first)
        end

        def self._identity_from_header(header)
          parsed = header.parsed_value
          return nil unless parsed

          uris = parsed.to_sip_uris
          return nil unless uris.length == 1

          uri = uris.first
          user_obj = uri.user
          user_str = user_obj ? user_obj.user.to_s : ""
          return nil if user_str.empty?

          if user_str.match(/\A\+?\d/)
            tn = user_str.gsub(/[^\d]/, "")
            return nil if tn.empty?

            { "tn" => tn }
          else
            scheme = uri.schema.to_s.downcase
            host = uri.host.to_s.downcase
            return nil if scheme.empty? || host.empty?

            port = uri.port
            default_port = (scheme == "sip" && port == 5060) ||
                           (scheme == "sips" && port == 5061)
            authority = "#{user_obj.user}@#{host}"
            authority = "#{authority}:#{port}" if port && !default_port
            { "uri" => "#{scheme}:#{authority}" }
          end
        rescue StandardError
          nil
        end

        def self._identity_matches?(from_sip, orig_passport)
          return false unless orig_passport.is_a?(Hash)

          tn = from_sip["tn"]
          uri = from_sip["uri"]
          passport_tn = orig_passport["tn"]
          passport_uri = orig_passport["uri"]

          if tn && passport_tn.is_a?(String)
            tn == passport_tn
          elsif uri && passport_uri.is_a?(String)
            uri == passport_uri.downcase
          else
            false
          end
        end

        def self._dest_matches?(to_sip, dest_passport)
          return false unless dest_passport.is_a?(Hash)

          tn = to_sip["tn"]
          uri = to_sip["uri"]
          dt = dest_passport["tn"]
          du = dest_passport["uri"]
          passport_tns = if dt
                           (dt.is_a?(Array) ? dt.flatten : [dt]).map(&:to_s)
                         else
                           []
                         end
          passport_uris = if du
                            (du.is_a?(Array) ? du.flatten : [du]).map(&:to_s)
                          else
                            []
                          end

          if tn && !passport_tns.empty?
            passport_tns.include?(tn)
          elsif uri && !passport_uris.empty?
            passport_uris.map(&:downcase).include?(uri.downcase)
          else
            false
          end
        end

        private_class_method :_extract_orig_identity, :_extract_dest_identity,
                             :_extract_identity, :_identity_from_header,
                             :_identity_matches?, :_dest_matches?
      end
    end
  end
end
