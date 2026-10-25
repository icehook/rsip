# frozen_string_literal: true

require "openssl"
require "json"
require_relative "canonicalizer"
require_relative "verification_result"

module RSIP
  module Auth
    module Identity
      # PASSporT token construction and verification (RFC 8225, RFC 8588).
      class Passport
        DEFAULT_ALGORITHM = "ES256"
        DEFAULT_TYP = "passport"
        DEFAULT_PPT = "shaken"
        DEFAULT_IAT_LEEWAY = 60
        ES256_JOSE_LENGTH = 64
        ES256_PART_LENGTH = 32

        RESERVED_HEADERS = %w[alg typ x5u ppt].freeze
        RESERVED_CLAIMS = %w[orig dest iat attest origid].freeze

        # Internal mutable decode result used during signing/verification.
        # Not part of the public API.
        # @api private
        DecodedToken = Struct.new(
          :valid, :code, :message,
          :header, :payload,
          :encoded_header, :encoded_payload,
          :encoded_signature, :signature_bytes,
          keyword_init: true
        )

        # Builds and signs a PASSporT token.
        def self.sign(orig:, dest:, private_key_pem:, x5u:,
                      iat: Time.now.to_i, profile: nil,
                      attest: nil, origid: nil,
                      additional_claims: {}, additional_headers: {})
          _validate_algorithm!("ES256")
          _validate_x5u!(x5u)
          _validate_iat!(iat, 0)

          is_shaken = [:shaken, "shaken"].include?(profile)
          if is_shaken
            _validate_attestation!(attest)
            _validate_origid!(origid)
          end

          private_key = OpenSSL::PKey.read(private_key_pem.to_s)
          unless private_key.is_a?(OpenSSL::PKey::EC) &&
                 _p256_curve?(private_key)
            raise ArgumentError,
                  "PASSporT signing requires a P-256 (prime256v1) EC private key"
          end

          orig_claim = _normalize_orig(orig, is_shaken)
          dest_claim = _normalize_dest(dest, is_shaken)

          header = { "alg" => "ES256", "typ" => DEFAULT_TYP, "x5u" => x5u }
          header["ppt"] = "shaken" if is_shaken
          additional_headers.each do |k, v|
            ks = k.to_s
            if RESERVED_HEADERS.include?(ks)
              raise ArgumentError, "Cannot override reserved header field: #{ks}"
            end

            header[ks] = v
          end

          payload = { "orig" => orig_claim, "dest" => dest_claim,
                      "iat" => iat.to_i }
          if is_shaken
            payload["attest"] = attest.to_s
            payload["origid"] = origid.to_s
          end
          additional_claims.each do |k, v|
            ks = k.to_s
            if RESERVED_CLAIMS.include?(ks)
              raise ArgumentError, "Cannot override reserved claim: #{ks}"
            end

            payload[ks] = v
          end

          _sign(header, payload, private_key)
        end

        # Verifies a PASSporT token and returns a {VerificationResult}.
        #
        # RFC 8225 Section 8: verification MUST verify the JWS signature
        # before accepting any claims.  This method is fail-closed:
        # +public_key+ must be a P-256 EC public key; a missing, nil, or
        # unsupported key fails with "unsupported_key_type" before any
        # claim evaluation.  To validate token structure and claims
        # without a signature (e.g. as a pre-check before certificate
        # validation), use {decode} and {_validate_claims}.
        def self.verify(token:, public_key: nil, now: Time.now.to_i,
                        iat_leeway: DEFAULT_IAT_LEEWAY, profile: :auto,
                        expected_x5u: nil)
          decoded = _decode_token(token)
          return _to_verification_result(decoded) unless decoded.valid

          # Validate header
          result = _validate_header_for_verify(decoded, profile, expected_x5u)
          return result unless result.valid

          # Verify signature BEFORE evaluating claims: a token signed with
          # the wrong key must fail as a signature failure, not leak claim
          # validity (e.g. iat freshness) from unauthenticated data.
          result = _verify_signature_to_result(
            decoded.encoded_header, decoded.encoded_payload,
            decoded.encoded_signature, decoded.header, decoded.payload,
            public_key
          )
          return result unless result.valid

          # Validate payload claims only after the signature is trusted.
          result = _validate_payload_for_verify(decoded, now, iat_leeway)
          return result unless result.valid

          VerificationResult.verified(
            header: decoded.header,
            payload: decoded.payload,
            profile: decoded.header["ppt"]
          )
        rescue ArgumentError => e
          _verification_error("malformed_token", e.message)
        end

        # Decodes a PASSporT token without signature verification.
        def self.decode(token)
          decoded = _decode_token(token)
          _to_verification_result(decoded)
        end

        # Validates the claims of a decoded PASSporT without a signature.
        #
        # Intended for pre-checks before certificate validation: callers
        # use {decode} to get the token structure, then this method to
        # evaluate claim freshness.  The cryptographic signature check
        # happens only in {verify}.
        def self._validate_claims(decoded, now: Time.now.to_i,
                                  iat_leeway: DEFAULT_IAT_LEEWAY)
          return decoded unless decoded.valid

          result = _validate_payload_for_verify(
            Struct.new(:payload, :header).new(
              decoded.payload, decoded.header
            ),
            now, iat_leeway
          )
          return result unless result.valid

          VerificationResult.verified(
            header: decoded.header,
            payload: decoded.payload,
            profile: decoded.header["ppt"]
          )
        end

        # Returns a verification error VerificationResult.
        def self._verification_error(code, message = nil)
          VerificationResult.new(
            valid: false, code: code.to_s, message: message
          )
        end

        # Converts a DecodedToken to a VerificationResult.
        def self._to_verification_result(decoded_token)
          return _verification_error(decoded_token.code, decoded_token.message) unless decoded_token.valid

          VerificationResult.verified(header: decoded_token.header, payload: decoded_token.payload)
        end

        private

        # Decodes and validates the compact JWS token structure.
        # Returns a DecodedToken (valid=false on structure errors).
        def self._decode_token(token)
          encoded_header, encoded_payload, encoded_signature =
            token.to_s.split(".", 3)

          unless encoded_header && encoded_payload && encoded_signature
            return _decoded_error("malformed_token",
                                  "PASSporT must be a compact JWS with three parts")
          end

          if encoded_header.empty? || encoded_payload.empty? ||
             encoded_signature.empty?
            return _decoded_error("malformed_token",
                                  "PASSporT parts must be non-empty")
          end

          if token.to_s.count(".") != 2
            return _decoded_error("malformed_token",
                                  "PASSporT must contain exactly two dots")
          end

          header_json = _base64url_decode(encoded_header)
          payload_json = _base64url_decode(encoded_payload)

          header = _parse_json_object(header_json, "protected header")
          payload = _parse_json_object(payload_json, "payload")

          if header.nil?
            return _decoded_error("malformed_token", "Invalid JOSE header JSON")
          end
          if payload.nil?
            return _decoded_error("malformed_token", "Invalid payload JSON")
          end

          unless header["typ"].to_s == DEFAULT_TYP
            return _decoded_error("malformed_token",
                                  "JOSE typ must be 'passport', got: #{header['typ']}")
          end

          x5u = header["x5u"].to_s
          if x5u.empty?
            return _decoded_error("missing_x5u",
                                  "JOSE header must contain an x5u HTTPS URL")
          end
          unless x5u.match(%r{\Ahttps://.+}i)
            return _decoded_error("missing_x5u", "x5u must be an HTTPS URL")
          end

          sig_raw = _base64url_decode(encoded_signature)
          unless sig_raw.bytesize == ES256_JOSE_LENGTH
            return _decoded_error("malformed_token",
                                  "ES256 signature must be exactly 64 bytes")
          end

          DecodedToken.new(
            valid: true, code: "verified",
            header: header, payload: payload,
            encoded_header: encoded_header,
            encoded_payload: encoded_payload,
            encoded_signature: encoded_signature,
            signature_bytes: sig_raw
          )
        end

        # Builds an error DecodedToken.
        def self._decoded_error(code, message)
          DecodedToken.new(
            valid: false, code: code.to_s, message: message
          )
        end

        # Validates JOSE header and returns VerificationResult if invalid.
        def self._validate_header_for_verify(decoded, profile, expected_x5u)
          alg = decoded.header["alg"].to_s
          unless alg == "ES256"
            return _verification_error(
              "unsupported_algorithm",
              "Unsupported algorithm: #{alg}"
            )
          end

          ppt = decoded.header["ppt"].to_s
          if [:shaken, "shaken"].include?(profile) && ppt != "shaken"
            return _verification_error(
              "unsupported_profile",
              "Expected profile 'shaken', got: #{ppt.inspect}"
            )
          end

          if expected_x5u && decoded.header["x5u"].to_s != expected_x5u
            return _verification_error(
              "x5u_mismatch",
              "x5u does not match expected value"
            )
          end

          VerificationResult.verified(header: decoded.header)
        end

        # Validates PASSporT payload claims and returns VerificationResult if invalid.
        def self._validate_payload_for_verify(decoded, now, iat_leeway)
          payload = decoded.payload

          iat = payload["iat"]
          if iat.nil? || !iat.is_a?(Integer) || iat <= 0
            return _verification_error(
              "invalid_iat",
              "PASSporT must have a positive integer iat"
            )
          end

          skew = (iat - now).abs
          if skew > iat_leeway
            return _verification_error(
              skew.positive? ? "iat_too_old" : "iat_in_future",
              "iat is outside accepted freshness window " \
              "(skew: #{skew}s, leeway: #{iat_leeway}s)"
            )
          end

          unless payload["orig"].is_a?(Hash) && !payload["orig"].empty?
            return _verification_error(
              "invalid_orig",
              "PASSporT must contain a non-empty orig claim"
            )
          end

          unless payload["dest"].is_a?(Hash) && !payload["dest"].empty?
            return _verification_error(
              "invalid_dest",
              "PASSporT must contain a non-empty dest claim"
            )
          end

          ppt = decoded.header["ppt"].to_s
          if ppt == "shaken"
            attest = payload["attest"].to_s
            unless %w[A B C].include?(attest)
              return _verification_error(
                "invalid_identity_header",
                "SHAKEN profile requires attest A, B, or C"
              )
            end

            origid = payload["origid"].to_s
            if origid.empty?
              return _verification_error(
                "invalid_identity_header",
                "SHAKEN profile requires origid claim"
              )
            end

            unless origid.match(/\A[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}\z/i)
              return _verification_error(
                "invalid_identity_header",
                "SHAKEN origid must be an RFC 4122 UUID"
              )
            end

            if payload["orig"]["tn"].nil? || payload["dest"]["tn"].nil?
              return _verification_error(
                "invalid_orig",
                "SHAKEN requires TN format orig/dest"
              )
            end
          end

          VerificationResult.verified(header: decoded.header, payload: payload)
        end

        # Verifies JWS signature and returns VerificationResult.
        def self._verify_signature_to_result(encoded_header, encoded_payload,
                                             encoded_signature, header, payload,
                                             public_key)
          unless public_key.is_a?(OpenSSL::PKey::EC) && _p256_curve?(public_key)
            return _verification_error(
              "unsupported_key_type",
              "Verification requires a P-256 EC key"
            )
          end

          signing_input = "#{encoded_header}.#{encoded_payload}"
          sig_raw = _base64url_decode(encoded_signature)
          der_sig = _es256_jose_to_der(sig_raw)

          verified = public_key.dsa_verify_asn1(
            OpenSSL::Digest::SHA256.digest(signing_input),
            der_sig
          )

          unless verified
            return _verification_error(
              "signature_failed",
              "PASSporT signature verification failed"
            )
          end

          VerificationResult.verified(header: header, payload: payload)
        end

        # Signs header and payload into a compact JWS token.
        def self._sign(header, payload, private_key)
          encoded_header = _base64url_encode(_canonical_json(header))
          encoded_payload = _base64url_encode(_canonical_json(payload))
          signing_input = "#{encoded_header}.#{encoded_payload}"

          der_sig = private_key.dsa_sign_asn1(
            OpenSSL::Digest::SHA256.digest(signing_input)
          )
          jose_sig = _der_to_es256_jose(der_sig)

          "#{signing_input}.#{_base64url_encode(jose_sig)}"
        end

        def self._canonical_json(hash)
          Identity::Canonicalizer.call(hash)
        end

        def self._normalize_orig(orig, is_shaken)
          if orig.is_a?(Hash)
            keys = orig.keys.map(&:to_s)
            unless keys.length == 1 && %w[tn uri].include?(keys.first)
              raise ArgumentError,
                    "orig must have exactly one key (tn or uri)"
            end
            if is_shaken && keys.first != "tn"
              raise ArgumentError,
                    "SHAKEN profile requires TN format orig"
            end
            { keys.first => orig.values.first.to_s }
          else
            { "tn" => orig.to_s }
          end
        end

        def self._normalize_dest(dest, is_shaken)
          if dest.is_a?(Hash)
            keys = dest.keys.map(&:to_s)
            unless keys.length == 1 && %w[tn uri].include?(keys.first)
              raise ArgumentError,
                    "dest must have exactly one key (tn or uri)"
            end
            if is_shaken && keys.first != "tn"
              raise ArgumentError,
                    "SHAKEN profile requires TN format dest"
            end
            { keys.first => Array(dest[keys.first]).flatten.map(&:to_s) }
          elsif dest.is_a?(Array)
            { "tn" => dest.map(&:to_s) }
          else
            { "tn" => [dest.to_s] }
          end
        end

        def self._validate_algorithm!(alg)
          return if alg.to_s.upcase == "ES256"

          raise ArgumentError, "Unsupported PASSporT algorithm: #{alg}"
        end

        def self._validate_attestation!(attest)
          return if %w[A B C].include?(attest.to_s)

          raise ArgumentError, "SHAKEN attestation must be A, B, or C"
        end

        def self._validate_origid!(origid)
          uuid = origid.to_s
          if uuid.empty?
            raise ArgumentError,
                  "SHAKEN profile requires origid (RFC 4122 UUID)"
          end

          return if uuid.match(
            /\A[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}\z/i
          )

          raise ArgumentError,
                "SHAKEN origid must be an RFC 4122 UUID"
        end

        def self._validate_x5u!(x5u)
          url = x5u.to_s
          if url.empty?
            raise ArgumentError, "x5u certificate URL is required"
          end

          return if url.match(%r{\Ahttps://.+}i)

          raise ArgumentError, "x5u must be an HTTPS URL"
        end

        def self._validate_iat!(iat, min_iat)
          i = iat.to_i
          return if i >= min_iat

          raise ArgumentError, "iat must be a positive integer"
        end

        def self._p256_curve?(key)
          name = key.group.curve_name.to_s.downcase
          name.gsub("-", "").include?("prime256v1") ||
            name.gsub("-", "").include?("p256")
        rescue StandardError
          false
        end

        def self._parse_json_object(raw, _label)
          obj = JSON.parse(raw)
          return nil unless obj.is_a?(Hash)

          obj
        rescue JSON::ParserError, ArgumentError
          nil
        end

        def self._base64url_encode(raw)
          [raw].pack("m0").tr("+/", "-_").delete("=")
        end

        def self._base64url_decode(raw)
          padded = raw.to_s.tr("-_", "+/")
          padding = (4 - (padded.length % 4)) % 4
          padded += "=" * padding
          padded.unpack1("m0")
        rescue ArgumentError
          raise ArgumentError, "Invalid base64url content"
        end

        def self._der_to_es256_jose(signature_der)
          asn1 = OpenSSL::ASN1.decode(signature_der)
          r = asn1.value[0].value.to_s(2)
          s = asn1.value[1].value.to_s(2)
          r = ("\x00" * (ES256_PART_LENGTH - r.bytesize)) + r
          s = ("\x00" * (ES256_PART_LENGTH - s.bytesize)) + s
          r + s
        end

        def self._es256_jose_to_der(signature_jose)
          unless signature_jose.bytesize == ES256_JOSE_LENGTH
            raise ArgumentError, "Invalid ES256 signature length"
          end

          r = OpenSSL::BN.new(signature_jose[0, ES256_PART_LENGTH], 2)
          s = OpenSSL::BN.new(signature_jose[ES256_PART_LENGTH, ES256_PART_LENGTH], 2)
          seq = OpenSSL::ASN1::Sequence([
            OpenSSL::ASN1::Integer(r),
            OpenSSL::ASN1::Integer(s)
          ])
          seq.to_der
        end

        private_class_method :_verification_error, :_to_verification_result,
                             :_decode_token, :_decoded_error,
                             :_validate_header_for_verify,
                             :_validate_payload_for_verify,
                             :_verify_signature_to_result,
                             :_sign, :_canonical_json,
                             :_normalize_orig, :_normalize_dest,
                             :_validate_algorithm!, :_validate_attestation!,
                             :_validate_origid!, :_validate_x5u!,
                             :_validate_iat!, :_p256_curve?,
                             :_parse_json_object,
                             :_base64url_encode, :_base64url_decode,
                             :_der_to_es256_jose, :_es256_jose_to_der
      end
    end
  end
end
