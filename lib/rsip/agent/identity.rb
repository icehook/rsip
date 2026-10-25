module RSIP
  class Agent
    # Agent-tier identity services: certificate/CRL/OCSP retrieval and
    # orchestrated SIP request verification.
    #
    # Requires Ruby >= 3.3 with async gems loaded via require "rsip/agent".
    module Identity
    end
  end
end

require_relative "identity/credential_fetcher"
require_relative "identity/verification_service"
