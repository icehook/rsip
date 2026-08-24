require "openssl"
require "multi_json"

module RSIP
  module Auth
    # SHAKEN/STIR helpers for SIP Identity and PASSporT handling.
    #
    # Implements practical signing/verification helpers for:
    # - RFC 8224 Authenticated Identity Management in SIP
    # - RFC 8225 PASSporT token structure and claims
    # - RFC 8226 certificate-backed key distribution support via x5u/cert input
    # - RFC 8588 SHAKEN PASSporT profile defaults (ppt=shaken, attest, origid)
    class ShakenStir
      DEFAULT_ALGORITHM = "ES256".freeze
      DEFAULT_PPT = "shaken".freeze
      DEFAULT_TYP = "passport".freeze
      DEFAULT_IAT_LEEWAY = 60
      ES256_JOSE_LENGTH = 64
      ES256_PART_LENGTH = 32

      # Builds and signs a SHAKEN PASSporT token.
      #
      # RFC 8225 defines the PASSporT JWT structure, and RFC 8588 defines
      # SHAKEN-specific claims and header defaults used here.
      #
      # @param orig [String, Hash] calling party identity, typically a TN
      # @param dest [String, Array<String>, Hash] destination TN(s)
      # @param attest [String] SHAKEN attestation level ("A", "B", or "C")
      # @param origid [String] SHAKEN origination identifier
      # @param x5u [String] certificate URL for verifier key retrieval (RFC 8226)
      # @param private_key_pem [String] PEM-encoded EC private key for ES256 signing
      # @param iat [Integer] issued-at epoch seconds (defaults to current time)
      # @param additional_claims [Hash] optional extra PASSporT claims
      # @param additional_headers [Hash] optional extra JOSE header fields
      # @param algorithm [String] JOSE alg value (currently ES256 only)
      # @return [String] compact JWS PASSporT token
      # @raise [ArgumentError] when inputs are invalid or unsupported
      def self.sign_passport(orig:, dest:, attest:, origid:, x5u:, private_key_pem:,
                             iat: Time.now.to_i, additional_claims: {},
                             additional_headers: {}, algorithm: DEFAULT_ALGORITHM)
        ensure_supported_algorithm!(algorithm)
        ensure_valid_attestation!(attest)

        private_key = OpenSSL::PKey.read(private_key_pem.to_s)
        unless private_key.is_a?(OpenSSL::PKey::EC)
          raise ArgumentError, "SHAKEN/STIR requires an EC private key for ES256"
        end

        header = {
          "alg" => algorithm,
          "ppt" => DEFAULT_PPT,
          "typ" => DEFAULT_TYP,
          "x5u" => x5u
        }.merge(stringify_keys(additional_headers))

        claims = {
          "orig" => normalize_orig_claim(orig),
          "dest" => normalize_dest_claim(dest),
          "iat" => iat.to_i,
          "attest" => attest,
          "origid" => origid
        }.merge(stringify_keys(additional_claims))

        encoded_header = base64url_encode(MultiJson.dump(header))
        encoded_claims = base64url_encode(MultiJson.dump(claims))
        signing_input = "#{encoded_header}.#{encoded_claims}"

        der_signature = private_key.dsa_sign_asn1(OpenSSL::Digest::SHA256.digest(signing_input))
        jose_signature = der_to_es256_jose(der_signature)

        "#{signing_input}.#{base64url_encode(jose_signature)}"
      end

      # Verifies a PASSporT token signature and basic SHAKEN claims.
      #
      # RFC 8224 Section 6 requires identity freshness checks via iat and
      # RFC 8226 provides certificate/key retrieval context represented by x5u.
      #
      # @param passport [String] compact JWS PASSporT token
      # @param public_key_pem [String, nil] PEM-encoded EC public key
      # @param certificate_pem [String, nil] PEM-encoded X.509 certificate
      # @param expected_x5u [String, nil] expected x5u value for token binding
      # @param now [Integer] current epoch seconds for time validation
      # @param iat_leeway [Integer] accepted future/past skew around iat
      # @return [Hash{String => Object}] verification result with keys:
      #   "valid", "header", "payload", "errors"
      def self.verify_passport(passport:, public_key_pem: nil, certificate_pem: nil,
                               expected_x5u: nil, now: Time.now.to_i,
                               iat_leeway: DEFAULT_IAT_LEEWAY)
        result = decode_passport(passport)
        header = result["header"]
        payload = result["payload"]
        errors = []

        begin
          ensure_supported_algorithm!(header["alg"])
        rescue ArgumentError => e
          errors << e.message
        end

        if header["ppt"] && header["ppt"] != DEFAULT_PPT
          errors << "Unsupported PASSporT profile: #{header["ppt"]}"
        end

        if expected_x5u && header["x5u"] != expected_x5u
          errors << "x5u does not match expected value"
        end

        cert = nil
        if certificate_pem
          cert = OpenSSL::X509::Certificate.new(certificate_pem)
          timestamp = Time.at(now.to_i)
          errors << "Certificate is not currently valid" if timestamp < cert.not_before || timestamp > cert.not_after
        end

        public_key = if cert
                       cert.public_key
                     elsif public_key_pem
                       OpenSSL::PKey.read(public_key_pem.to_s)
                     end

        unless public_key && public_key.is_a?(OpenSSL::PKey::EC)
          errors << "An EC public key or certificate is required for verification"
          return { "valid" => false, "header" => header, "payload" => payload, "errors" => errors }
        end

        iat = payload["iat"].to_i
        if payload["iat"].nil? || iat <= 0
          errors << "PASSporT payload is missing a valid iat claim"
        elsif (iat - now.to_i).abs > iat_leeway.to_i
          errors << "PASSporT iat is outside accepted freshness window"
        end

        unless %w[A B C].include?(payload["attest"].to_s)
          errors << "PASSporT payload contains invalid attestation"
        end

        signing_input = "#{result["encoded_header"]}.#{result["encoded_payload"]}"
        jose_signature = base64url_decode(result["encoded_signature"])
        der_signature = es256_jose_to_der(jose_signature)

        verified = public_key.dsa_verify_asn1(
          OpenSSL::Digest::SHA256.digest(signing_input),
          der_signature
        )

        errors << "PASSporT signature verification failed" unless verified

        {
          "valid" => errors.empty?,
          "header" => header,
          "payload" => payload,
          "errors" => errors
        }
      rescue ArgumentError => e
        {
          "valid" => false,
          "header" => {},
          "payload" => {},
          "errors" => [e.message]
        }
      end

      # Builds a SIP Identity header value from a PASSporT token.
      #
      # RFC 8224 Section 7 defines Identity header parameters +info+, +alg+, and
      # +ppt+, while RFC 8588 specifies SHAKEN defaults.
      #
      # @param passport [String] compact PASSporT token
      # @param info [String] certificate reference URI
      # @param algorithm [String] Identity alg parameter (defaults to ES256)
      # @param ppt [String] PASSporT profile (defaults to shaken)
      # @return [String] Identity header value
      def self.build_identity_header(passport:, info:, algorithm: DEFAULT_ALGORITHM, ppt: DEFAULT_PPT)
        "#{passport};info=<#{info}>;alg=#{algorithm};ppt=#{ppt}"
      end

      # Parses a SIP Identity header value into token and parameters.
      #
      # @param value [String] raw Identity header value
      # @return [Hash{String => Object}] with keys "passport" and "params"
      def self.parse_identity_header(value)
        segments = value.to_s.split(";")
        passport = segments.shift.to_s.strip
        params = {}

        segments.each do |segment|
          key, raw = segment.split("=", 2)
          next if key.nil? || key.strip.empty?

          val = raw.to_s.strip
          val = val[1..-2] if val.start_with?("<") && val.end_with?(">")
          val = val[1..-2] if val.start_with?("\"") && val.end_with?("\"")
          params[key.strip.downcase] = val
        end

        { "passport" => passport, "params" => params }
      end

      # Decodes a compact PASSporT token into structured hashes.
      #
      # @param passport [String] compact JWS token
      # @return [Hash{String => Object}] decoded header/payload and encoded parts
      # @raise [ArgumentError] when token is malformed
      def self.decode_passport(passport)
        encoded_header, encoded_payload, encoded_signature = passport.to_s.split(".", 3)
        unless encoded_header && encoded_payload && encoded_signature
          raise ArgumentError, "PASSporT must be a compact token with three parts"
        end

        header = MultiJson.load(base64url_decode(encoded_header))
        payload = MultiJson.load(base64url_decode(encoded_payload))

        {
          "header" => header,
          "payload" => payload,
          "encoded_header" => encoded_header,
          "encoded_payload" => encoded_payload,
          "encoded_signature" => encoded_signature
        }
      rescue MultiJson::ParseError
        raise ArgumentError, "PASSporT contains invalid JSON"
      end

      # @api private
      def self.ensure_supported_algorithm!(algorithm)
        return if algorithm.to_s.upcase == DEFAULT_ALGORITHM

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
      def self.normalize_orig_claim(orig)
        return stringify_keys(orig) if orig.is_a?(Hash)

        { "tn" => orig.to_s }
      end
      private_class_method :normalize_orig_claim

      # @api private
      def self.normalize_dest_claim(dest)
        return stringify_keys(dest) if dest.is_a?(Hash)

        { "tn" => Array(dest).compact.map { |d| d.to_s } }
      end
      private_class_method :normalize_dest_claim

      # @api private
      def self.base64url_encode(raw)
        [raw].pack("m0").tr("+/", "-_").delete("=")
      end
      private_class_method :base64url_encode

      # @api private
      def self.base64url_decode(raw)
        padded = raw.to_s.tr("-_", "+/")
        padding = (4 - (padded.length % 4)) % 4
        padded = padded + ("=" * padding)
        padded.unpack1("m0")
      rescue ArgumentError
        raise ArgumentError, "PASSporT contains invalid base64url content"
      end
      private_class_method :base64url_decode

      # @api private
      def self.der_to_es256_jose(signature_der)
        asn1 = OpenSSL::ASN1.decode(signature_der)
        r = asn1.value[0].value.to_s(2)
        s = asn1.value[1].value.to_s(2)
        r = ("\x00" * (ES256_PART_LENGTH - r.bytesize)) + r
        s = ("\x00" * (ES256_PART_LENGTH - s.bytesize)) + s
        r + s
      end
      private_class_method :der_to_es256_jose

      # @api private
      def self.es256_jose_to_der(signature_jose)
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
      private_class_method :es256_jose_to_der

      # @api private
      def self.stringify_keys(hash)
        return {} if hash.nil?

        out = {}
        hash.each { |k, v| out[k.to_s] = v }
        out
      end
      private_class_method :stringify_keys
    end
  end
end
