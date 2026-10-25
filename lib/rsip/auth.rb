# frozen_string_literal: true

module RSIP
  # Namespace for SIP authentication helpers.
  #
  # @see RSIP::Auth::DigestChallenge for Digest challenge generation (RFC 3261 s.22.2)
  module Auth
  end
end

require_relative "auth/digest_challenge"
require_relative "auth/digest_response"
require_relative "auth/shaken_stir"
require_relative "auth/identity"
