require_relative "identity"

module RSIP
  module Auth
    # SHAKEN/STIR helpers for SIP Identity and PASSporT handling.
    #
    # Implements practical signing/verification helpers for:
    # - RFC 8224 Authenticated Identity Management in SIP
    # - RFC 8225 PASSporT token structure and claims
    # - RFC 8226 certificate-backed key distribution support via x5u/cert input
    # - RFC 8588 SHAKEN PASSporT profile defaults (ppt=shaken, attest, origid)
    #
    # @deprecated Use {RSIP::Auth::Identity::Passport} directly for new code.
    #   These class methods delegate to the identity module and remain available
    #   for backward compatibility.
    class ShakenStir
      DEFAULT_ALGORITHM = "ES256".freeze
      DEFAULT_PPT = "shaken".freeze
      DEFAULT_TYP = "passport".freeze
      DEFAULT_IAT_LEEWAY = 60

      # Builds and signs a SHAKEN PASSporT token.
      #
      # Delegates to {RSIP::Auth::Identity::Passport.sign}.
      #
      # @param orig [String, Hash] calling party identity
      # @param dest [String, Array<String>, Hash] destination identity
      # @param attest [String] SHAKEN attestation level ("A", "B", or "C")
      # @param origid [String] SHAKEN origination identifier (RFC 4122 UUID)
      # @param x5u [String] certificate URL for verifier key retrieval
      # @param private_key_pem [String] PEM-encoded EC private key for ES256 signing
      # @param iat [Integer] issued-at epoch seconds
      # @param additional_claims [Hash] optional extra PASSporT claims
      # @param additional_headers [Hash] optional extra JOSE header fields
      # @param algorithm [String] JOSE alg value (currently ES256 only)
      # @return [String] compact JWS PASSporT token
      # @raise [ArgumentError] when inputs are invalid or unsupported
      def self.sign_passport(orig:, dest:, attest:, origid:, x5u:,
                             private_key_pem:, iat: Time.now.to_i,
                             additional_claims: {},
                             additional_headers: {},
                             algorithm: DEFAULT_ALGORITHM)
        ensure_supported_algorithm!(algorithm)
        ensure_valid_attestation!(attest)
        ensure_valid_origid!(origid)

        RSIP::Auth::Identity::Passport.sign(
          orig: orig,
          dest: dest,
          private_key_pem: private_key_pem,
          x5u: x5u,
          iat: iat,
          profile: :shaken,
          attest: attest,
          origid: origid,
          additional_claims: additional_claims,
          additional_headers: additional_headers
        )
      end

      # Verifies a PASSporT token signature and basic SHAKEN claims.
      #
      # Delegates to {RSIP::Auth::Identity::Passport.decode} and
      # {RSIP::Auth::Identity::Passport.verify}.
      #
      # @param passport [String] compact JWS PASSporT token
      # @param public_key_pem [String, nil] PEM-encoded EC public key
      # @param certificate_pem [String, nil] PEM-encoded X.509 certificate
      # @param expected_x5u [String, nil] expected x5u value for token binding
      # @param now [Integer] current epoch seconds for time validation
      # @param iat_leeway [Integer] accepted future/past skew around iat
      # @return [Hash{String => Object}] verification result with keys:
      #   "valid", "header", "payload", "errors"
      #
      # RFC 8225 Section 8: verification is fail-closed.  When neither
      # +public_key_pem+ nor +certificate_pem+ is supplied the signature
      # cannot be checked and the result is invalid with an error.
      def self.verify_passport(passport:, public_key_pem: nil,
                               certificate_pem: nil, expected_x5u: nil,
                               now: Time.now.to_i,
                               iat_leeway: DEFAULT_IAT_LEEWAY)
        # Validate inputs upfront for backward-compatible error messages
        header, payload = _decode_for_compat(passport)
        errors = []

        unless public_key_pem || certificate_pem
          return {
            "valid" => false,
            "header" => header || {},
            "payload" => payload || {},
            "errors" => [
              "PASSporT verification requires public_key_pem or certificate_pem"
            ]
          }
        end

        # Verify with Passport (fail-closed: key is always present here)
        public_key = nil
        if certificate_pem
          cert = OpenSSL::X509::Certificate.new(certificate_pem)
          public_key = cert.public_key
        elsif public_key_pem
          public_key = OpenSSL::PKey.read(public_key_pem.to_s)
        end

        result = RSIP::Auth::Identity::Passport.verify(
          token: passport,
          public_key: public_key,
          now: now,
          iat_leeway: iat_leeway,
          profile: :auto,
          expected_x5u: expected_x5u
        )

        if !result.valid && result.message
          errors << result.message
        end

        {
          "valid" => errors.empty?,
          "header" => header,
          "payload" => payload,
          "errors" => errors
        }
      rescue ArgumentError => e
        {
          "valid" => false,
          "header" => header || {},
          "payload" => payload || {},
          "errors" => [e.message]
        }
      end

      # Builds a SIP Identity header value from a PASSporT token.
      #
      # Delegates to {RSIP::Auth::Identity::HeaderValue.build}.
      #
      # @param passport [String] compact PASSporT token
      # @param info [String] certificate reference URI
      # @param algorithm [String] Identity alg parameter (defaults to ES256)
      # @param ppt [String] PASSporT profile (defaults to shaken)
      # @return [String] Identity header value
      def self.build_identity_header(passport:, info:,
                                     algorithm: DEFAULT_ALGORITHM,
                                     ppt: DEFAULT_PPT)
        RSIP::Auth::Identity::HeaderValue.build(
          token: passport,
          info: info,
          alg: algorithm,
          ppt: ppt
        )
      end

      # Parses a SIP Identity header value into token and parameters.
      #
      # Delegates to {RSIP::Auth::Identity::HeaderValue.parse}.
      #
      # @param value [String] raw Identity header value
      # @return [Hash{String => Object}] with keys "passport" and "params"
      def self.parse_identity_header(value)
        parsed = RSIP::Auth::Identity::HeaderValue.parse(value)

        {
          "passport" => parsed["token"] || "",
          "params" => parsed["params"] || {}
        }
      end

      # Decodes a compact PASSporT token into structured hashes.
      #
      # Delegates to {RSIP::Auth::Identity::Passport.decode}.
      #
      # @param passport [String] compact JWS token
      # @return [Hash{String => Object}] decoded header/payload and encoded parts
      # @raise [ArgumentError] when token is malformed
      def self.decode_passport(passport)
        result = RSIP::Auth::Identity::Passport.decode(passport)

        unless result.valid
          raise ArgumentError, result.message || "PASSporT decode failed"
        end

        # Reconstruct encoded parts from the compact token
        encoded_header, encoded_payload, encoded_signature = passport.to_s.split(".", 3)

        {
          "header" => result.header,
          "payload" => result.payload,
          "encoded_header" => encoded_header,
          "encoded_payload" => encoded_payload,
          "encoded_signature" => encoded_signature
        }
      end

      # @api private
      def self.ensure_supported_algorithm!(algorithm)
        return if algorithm.to_s.upcase == "ES256"

        raise ArgumentError, "Unsupported SHAKEN/STIR algorithm: #{algorithm}"
      end
      private_class_method :ensure_supported_algorithm!

      # @api private
      def self.ensure_valid_attestation!(attest)
        return if %w[A B C].include?(attest.to_s)

        raise ArgumentError, "SHAKEN attestation must be A, B, or C"
      end
      private_class_method :ensure_valid_attestation!

      # @api private
      def self.ensure_valid_origid!(origid)
        uuid = origid.to_s
        if uuid.empty?
          raise ArgumentError, "SHAKEN origid is required"
        end

        return if uuid.match(
          /\A[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}\z/i
        )

        raise ArgumentError, "SHAKEN origid must be an RFC 4122 UUID"
      end
      private_class_method :ensure_valid_origid!

      # Decodes a passport for backward-compatible error messages.
      def self._decode_for_compat(passport)
        decoded = RSIP::Auth::Identity::Passport.decode(passport)
        [decoded.header, decoded.payload]
      rescue ArgumentError => e
        raise ArgumentError, e.message
      end
      private_class_method :_decode_for_compat
    end
  end
end
