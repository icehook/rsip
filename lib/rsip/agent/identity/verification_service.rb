# frozen_string_literal: true

module RSIP
  class Agent
    module Identity
      # Orchestrates credential retrieval and PASSporT verification for
      # SIP requests carrying Identity headers.
      #
      # This service coordinates:
      # 1. Parsing the Identity header to obtain the x5u certificate URL
      # 2. Using CredentialFetcher to retrieve the certificate chain and revocation status
      # 3. Delegating to RSIP::Auth::Identity::VerificationService for core verification
      #
      # Policy decisions (accept/reject/route) remain with the caller.
      class VerificationService
        def initialize(fetcher:, trust_store:, authorization: nil,
                       iat_leeway: 60)
          @fetcher = fetcher
          @trust_store = trust_store
          @authorization = authorization
          @iat_leeway = iat_leeway
        end

        # Verifies a SIP request by fetching credentials and validating.
        #
        # @param request [RSIP::Message::SIPRequest] the request to verify
        # @param now [Integer] current epoch seconds
        # @return [RSIP::Auth::Identity::VerificationResult]
        def verify(request, now: Time.now.to_i)
          identity_headers = request.headers_by_key("identity")
          if identity_headers.empty?
            return _result("missing_identity", "No Identity header present", 428)
          end

          if identity_headers.length > 1
            return _result("invalid_identity_header",
                           "Multiple Identity headers not supported", 438)
          end

          parsed = RSIP::Auth::Identity::HeaderValue.parse(
            identity_headers.first.value.to_s
          )
          unless parsed["valid"]
            return _result("invalid_identity_header",
                           Array(parsed["errors"]).join("; "), 438)
          end

          info_url = parsed["params"]["info"]
          unless info_url
            return _result("bad_identity_info", "No info URL in Identity header", 436)
          end

          begin
            bundle = @fetcher.fetch(info_url, now: Time.at(now))
          rescue RSIP::SIPError => e
            return _result("bad_identity_info", e.message, 436)
          rescue StandardError => e
            return _result("bad_identity_info",
                           "Credential retrieval failed: #{e.message}", 436)
          end

          RSIP::Auth::Identity::VerificationService.verify(
            request,
            certificate_chain_pem: bundle.certificate_chain_pem,
            trust_store: @trust_store,
            now: now,
            iat_leeway: @iat_leeway,
            revocation: bundle.revocation_status,
            authorization: @authorization
          )
        end

        private

        def _result(code, message, status_code)
          RSIP::Auth::Identity::VerificationResult.new(
            valid: false, code: code, message: message,
            status_code: status_code
          )
        end
      end
    end
  end
end
