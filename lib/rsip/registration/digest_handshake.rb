require "rsip/auth/digest_response"

module RSIP
  module Registration
    # Builds the Authorization value for a digest challenge.
    #
    # RFC 7616 Section 3.4: the client answers a challenge with the digest of
    # its credentials, the challenge parameters, and the request target. The
    # registration client supplies the credentials; this module owns the
    # challenge parsing and the response header construction.
    module DigestHandshake
      module_function

      # Builds the Authorization header value for a challenge.
      #
      # @param challenge_value [String] the WWW-Authenticate or Proxy-Authenticate value
      # @param username [String]
      # @param password [String]
      # @param uri [String] the request target the digest covers
      # @param method [String] the request method
      # @return [String, nil] the header value, nil when the challenge or
      #   credentials are unusable
      def authorization(challenge_value, username:, password:, uri:, method:)
        return nil if challenge_value.to_s.strip.empty?
        return nil if username.to_s.empty? || password.to_s.empty?

        challenge = params(challenge_value)
        return nil if challenge["realm"].to_s.empty? || challenge["nonce"].to_s.empty?

        computed = RSIP::Auth::DigestResponse.compute(
          :challenge => challenge,
          :username => username,
          :password => password,
          :method => method,
          :uri => uri
        )

        RSIP::Auth::DigestResponse.build_header(computed)
      rescue ArgumentError
        # RFC 7616 Section 3.7: a client is encouraged to fail gracefully when the
        # server names only mechanisms it cannot handle. An algorithm this
        # implementation cannot compute therefore yields no authorization, which
        # the caller reports as a failed challenge. Anything else is a defect and
        # is left to propagate.
        nil
      end

      # Parses a challenge into its parameters.
      #
      # RFC 7616 Section 3.4: parameters are comma-separated `name=value` pairs,
      # where a value may be a quoted string or a bare token.
      #
      # @param challenge_value [String] the challenge value, with or without the
      #   "Digest" scheme prefix
      # @return [Hash<String, String>] lowercase parameter names to values
      def params(challenge_value)
        raw = challenge_value.to_s.sub(/\ADigest\s+/i, "")
        parsed = {}

        raw.scan(/([A-Za-z][A-Za-z0-9_-]*)\s*=\s*(?:"([^"]*)"|([^,\s]+))/) do |k, quoted, token|
          parsed[k.downcase] = quoted || token
        end

        parsed
      end
    end
  end
end
