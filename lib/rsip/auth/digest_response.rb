# frozen_string_literal: true

require "digest/md5"
require "securerandom"

module RSIP
  module Auth
    # Computes Digest authentication credentials for a SIP UAC (client side).
    #
    # Implements RFC 3261 Section 22.2 and RFC 7616 digest response computation,
    # producing the parameter hash needed to build an Authorization or
    # Proxy-Authorization header.
    #
    # @example Basic usage (no qop)
    #   challenge = { "realm" => "sip.example.com", "nonce" => "abc123" }
    #   params = RSIP::Auth::DigestResponse.compute(
    #     challenge: challenge,
    #     username:  "alice",
    #     password:  "secret",
    #     method:    "REGISTER",
    #     uri:       "sip:sip.example.com"
    #   )
    #   header_value = RSIP::Auth::DigestResponse.build_header(params)
    #   # => 'Digest username="alice", realm="sip.example.com", ...'
    #
    # @see https://tools.ietf.org/html/rfc3261#section-22.2 RFC 3261 Section 22.2
    # @see https://tools.ietf.org/html/rfc7616 RFC 7616 HTTP Digest Authentication
    class DigestResponse
      # Keys whose values must be double-quoted in a Digest Authorization header.
      # @api private
      QUOTED_KEYS = %w[username realm nonce uri cnonce response opaque].freeze
      private_constant :QUOTED_KEYS

      # Canonical key order for the Authorization header value per RFC convention.
      # @api private
      HEADER_KEY_ORDER = %w[username realm nonce uri algorithm qop nc cnonce response opaque].freeze
      private_constant :HEADER_KEY_ORDER

      # Computes Digest authentication response parameters for a UAC request.
      #
      # The returned hash contains all parameters needed to construct an
      # Authorization or Proxy-Authorization header.  Keys +nc+ and +cnonce+ are
      # only present when the challenge includes a +qop+ directive.
      # The +opaque+ key is forwarded verbatim from the challenge when present.
      #
      # @param challenge [Hash{String => String}] parsed challenge parameters from a
      #   WWW-Authenticate or Proxy-Authenticate header.  Expected keys:
      #   +realm+, +nonce+, and optionally +algorithm+, +qop+, +opaque+.
      # @param username [String] SIP username
      # @param password [String] plaintext password
      # @param method [String] SIP request method (e.g. "INVITE", "REGISTER")
      # @param uri [String] Request-URI string (e.g. "sip:bob@example.com")
      # @param body [String, nil] message body; only relevant when qop is "auth-int"
      # @param cnonce [String, nil] client nonce override; generated via SecureRandom
      #   when not provided.  Useful for deterministic testing.
      # @param nc [String, nil] nonce-count override (8 hex digits, e.g. "00000001").
      #   Defaults to "00000001".  Callers that track nonce reuse should pass the
      #   current count.
      # @return [Hash{String => String}] response parameters
      def self.compute(challenge:, username:, password:, method:, uri:,
                       body: nil, cnonce: nil, nc: nil)
        realm     = challenge["realm"]
        nonce     = challenge["nonce"]
        algorithm = challenge["algorithm"] || "MD5"
        qop       = challenge["qop"]

        nc     ||= "00000001"
        cnonce ||= SecureRandom.hex(8)

        ha1 = compute_ha1(username, realm, password, algorithm, nonce, cnonce)
        ha2 = compute_ha2(method, uri, qop, body)

        response =
          if qop == "auth" || qop == "auth-int"
            Digest::MD5.hexdigest("#{ha1}:#{nonce}:#{nc}:#{cnonce}:#{qop}:#{ha2}")
          else
            Digest::MD5.hexdigest("#{ha1}:#{nonce}:#{ha2}")
          end

        params = {
          "username"  => username,
          "realm"     => realm,
          "nonce"     => nonce,
          "uri"       => uri,
          "algorithm" => algorithm,
          "response"  => response,
        }

        if qop
          params["qop"]    = qop
          params["nc"]     = nc
          params["cnonce"] = cnonce
        end

        params["opaque"] = challenge["opaque"] if challenge.key?("opaque")

        params
      end

      # Formats the hash returned by {compute} into the value portion of an
      # Authorization or Proxy-Authorization header.
      #
      # Per RFC 7616 the following values are double-quoted: +username+, +realm+,
      # +nonce+, +uri+, +cnonce+, +response+, +opaque+.  The values +algorithm+,
      # +qop+, and +nc+ are unquoted tokens.  Keys absent from +params+ are omitted.
      #
      # @param params [Hash{String => String}] response parameters, as returned by
      #   {compute}
      # @param proxy [Boolean] unused in the returned string; included for
      #   documentation purposes.  When +true+ the caller should use the value as
      #   a Proxy-Authorization header; when +false+ (default) as Authorization.
      # @return [String] formatted header value starting with "Digest "
      #
      # @example
      #   params = { "username" => "alice", "realm" => "sip.example.com",
      #              "nonce" => "abc123", "uri" => "sip:sip.example.com",
      #              "algorithm" => "MD5", "response" => "deadbeef" }
      #   DigestResponse.build_header(params)
      #   # => 'Digest username="alice", realm="sip.example.com", nonce="abc123", ...'
      def self.build_header(params, proxy: false)
        ordered_keys = HEADER_KEY_ORDER.select { |k| params.key?(k) }
        extra_keys   = params.keys - HEADER_KEY_ORDER
        all_keys     = ordered_keys + extra_keys

        parts = all_keys.map do |key|
          value = params[key]
          if QUOTED_KEYS.include?(key)
            "#{key}=\"#{value}\""
          else
            "#{key}=#{value}"
          end
        end

        "Digest #{parts.join(", ")}"
      end

      # @api private
      def self.compute_ha1(username, realm, password, algorithm, nonce, cnonce)
        base = Digest::MD5.hexdigest("#{username}:#{realm}:#{password}")
        if algorithm == "MD5-sess"
          Digest::MD5.hexdigest("#{base}:#{nonce}:#{cnonce}")
        else
          base
        end
      end
      private_class_method :compute_ha1

      # @api private
      def self.compute_ha2(method, uri, qop, body)
        if qop == "auth-int"
          body_hash = Digest::MD5.hexdigest(body.to_s)
          Digest::MD5.hexdigest("#{method}:#{uri}:#{body_hash}")
        else
          Digest::MD5.hexdigest("#{method}:#{uri}")
        end
      end
      private_class_method :compute_ha2
    end
  end
end
