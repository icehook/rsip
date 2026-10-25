# frozen_string_literal: true

module RSIP
  module Auth
    module Identity
      # Immutable verification result returned by PASSporT and certificate
      # verification operations.
      #
      # RFC 8224 Section 6 defines the verification outcomes mapped to SIP
      # response status codes; this object captures the full result in a
      # machine-readable format without exposing sensitive key material
      # or full certificate PEM bodies.
      #
      # @attr_reader valid [Boolean] whether verification passed all checks
      # @attr_reader code [String] machine-readable result code
      # @attr_reader message [String, nil] human-readable explanation
      # @attr_reader status_code [Integer, nil] SIP status code when verification failed
      # @attr_reader profile [String, nil] PASSporT profile ("shaken" or nil)
      # @attr_reader header [Hash] decoded JOSE header (frozen)
      # @attr_reader payload [Hash] decoded PASSporT claims (frozen)
      # @attr_reader certificate [String, nil] subject CN of the verified certificate
      class VerificationResult
        RESULT_CODES = {
          verified: "verified",
          missing_identity: "missing_identity",
          bad_identity_info: "bad_identity_info",
          unsupported_certificate: "unsupported_certificate",
          invalid_identity_header: "invalid_identity_header",
          malformed_token: "malformed_token",
          unsupported_algorithm: "unsupported_algorithm",
          unsupported_profile: "unsupported_profile",
          missing_x5u: "missing_x5u",
          x5u_mismatch: "x5u_mismatch",
          invalid_iat: "invalid_iat",
          iat_too_old: "iat_too_old",
          iat_in_future: "iat_in_future",
          invalid_orig: "invalid_orig",
          invalid_dest: "invalid_dest",
          orig_mismatch: "orig_mismatch",
          dest_mismatch: "dest_mismatch",
          signature_failed: "signature_failed",
          unsupported_key_type: "unsupported_key_type",
          chain_untrusted: "chain_untrusted",
          certificate_expired: "certificate_expired",
          certificate_not_yet_valid: "certificate_not_yet_valid",
          ca_leaf: "ca_leaf",
          wrong_leaf_key: "wrong_leaf_key",
          certificate_identity_unauthorized: "certificate_identity_unauthorized",
          claim_constraint_failed: "claim_constraint_failed",
          unknown_critical_extension: "unknown_critical_extension",
          revoked: "revoked",
          revocation_unknown: "revocation_unknown",
          revocation_stale: "revocation_stale"
        }.freeze

        SIP_STATUS_MAP = {
          missing_identity: 428,
          bad_identity_info: 436,
          unsupported_certificate: 437,
          invalid_identity_header: 438,
          malformed_token: 438,
          unsupported_algorithm: 438,
          unsupported_profile: 438,
          missing_x5u: 438,
          x5u_mismatch: 438,
          invalid_iat: 438,
          iat_too_old: 438,
          iat_in_future: 438,
          invalid_orig: 438,
          invalid_dest: 438,
          orig_mismatch: 438,
          dest_mismatch: 438,
          signature_failed: 438,
          unsupported_key_type: 437,
          chain_untrusted: 437,
          certificate_expired: 437,
          certificate_not_yet_valid: 437,
          ca_leaf: 437,
          wrong_leaf_key: 437,
          certificate_identity_unauthorized: 437,
          claim_constraint_failed: 437,
          unknown_critical_extension: 437,
          revoked: 437,
          revocation_unknown: 437,
          revocation_stale: 437
        }.freeze

        attr_reader :valid, :code, :message, :status_code,
                    :profile, :header, :payload, :certificate

        # @param valid [Boolean] whether verification passed
        # @param code [String] machine-readable result code
        # @param message [String, nil] human-readable explanation
        # @param status_code [Integer, nil] SIP status code
        # @param profile [String, nil] PASSporT profile
        # @param header [Hash] decoded JOSE header
        # @param payload [Hash] decoded PASSporT claims
        # @param certificate [String, nil] certificate subject CN
        def initialize(valid:, code:, message: nil, status_code: nil,
                       profile: nil, header: {}, payload: {},
                       certificate: nil)
          @valid = valid == true
          @code = code.to_s.freeze
          @message = message ? message.to_s.dup.freeze : nil
          @status_code = status_code ? status_code.to_i : _default_status_code(code)
          @profile = profile ? profile.to_s.dup.freeze : nil
          @header = _freeze_hash(header || {})
          @payload = _freeze_hash(payload || {})
          @certificate = certificate ? certificate.to_s.dup.freeze : nil
          freeze
        end

        # Returns a plain hash representation suitable for serialization.
        #
        # @return [Hash{String => Object}]
        def to_h
          {
            "valid" => @valid,
            "code" => @code,
            "message" => @message,
            "status_code" => @status_code,
            "profile" => @profile,
            "header" => @header,
            "payload" => @payload,
            "certificate" => @certificate
          }
        end

        # Factory for a "verified" (passed) result.
        #
        # @param header [Hash] decoded JOSE header
        # @param payload [Hash] decoded PASSporT claims
        # @param certificate [String, nil] certificate subject CN
        # @param profile [String, nil] PASSporT profile
        # @return [VerificationResult]
        def self.verified(header: {}, payload: {}, certificate: nil, profile: nil)
          new(
            valid: true,
            code: RESULT_CODES[:verified],
            header: header,
            payload: payload,
            certificate: certificate,
            profile: profile
          )
        end

        private

        # Looks up the SIP status code for a given result code.
        # @param code [String] machine-readable result code
        # @return [Integer, nil]
        def _default_status_code(result_code)
          SIP_STATUS_MAP[result_code.to_sym]
        end

        # Deep-freezes a hash (converts nested hashes to frozen hashes).
        # @param h [Hash]
        # @return [Hash]
        def _freeze_hash(hash_value)
          out = {}
          hash_value.each { |key, value| out[key.to_s] = value.is_a?(Hash) ? _freeze_hash(value) : value }
          out.freeze
        end
      end
    end
  end
end
