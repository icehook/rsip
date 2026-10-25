# frozen_string_literal: true

module RSIP
  module Auth
    # Namespace for PASSporT, Identity, and certificate identity services.
    #
    # Core tier (network-free):
    # - {RSIP::Auth::Identity::Passport} — PASSporT construction and verification
    # - {RSIP::Auth::Identity::Canonicalizer} — canonical JSON serialization
    # - {RSIP::Auth::Identity::VerificationResult} — immutable verification outcome
    # - {RSIP::Auth::Identity::RevocationStatus} — certificate revocation status
    # - {RSIP::Auth::Identity::HeaderValue} — Identity header parsing/building
    # - {RSIP::Auth::Identity::AuthenticationService} — SIP request signing
    # - {RSIP::Auth::Identity::VerificationService} — core SIP request verification
    # - {RSIP::Auth::Identity::CertificateValidator} — certificate chain and identity
    #
    # Agent tier (networking):
    # - {RSIP::Agent::Identity::CredentialFetcher} — HTTPS certificate/CRL/OCSP retrieval
    # - {RSIP::Agent::Identity::VerificationService} — orchestrated fetch+verify
    module Identity
    end
  end
end

require_relative "identity/canonicalizer"
require_relative "identity/revocation_status"
require_relative "identity/verification_result"
require_relative "identity/passport"
require_relative "identity/header_value"
require_relative "identity/authentication_service"
require_relative "identity/verification_service"
require_relative "identity/certificate_validator"
