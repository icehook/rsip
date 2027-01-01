# frozen_string_literal: true

require "digest/md5"
require "openssl"
require "securerandom"

module RSIP
  module Auth
    # Computes Digest authentication credentials for a SIP UAC (client side).
    #
    # Implements RFC 3261 Section 22.2, RFC 7616, and RFC 8760 digest response
    # computation, producing the parameter hash needed to build an Authorization or
    # Proxy-Authorization header.
    #
    # Supported algorithms (RFC 8760 Section 4.1):
    # - MD5 / MD5-sess          (RFC 3261 / RFC 7616)
    # - SHA-256 / SHA-256-sess  (RFC 8760)
    # - SHA-512-256 / SHA-512-256-sess (RFC 8760)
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
    # @example SHA-256 (RFC 8760)
    #   challenge = { "realm" => "sip.example.com", "nonce" => "abc123",
    #                 "algorithm" => "SHA-256", "qop" => "auth" }
    #   params = RSIP::Auth::DigestResponse.compute(challenge: challenge, ...)
    #
    # @see https://tools.ietf.org/html/rfc3261#section-22.2 RFC 3261 Section 22.2
    # @see https://tools.ietf.org/html/rfc7616 RFC 7616 HTTP Digest Authentication
    # @see https://tools.ietf.org/html/rfc8760 RFC 8760 Strengthening Digest Auth
    class DigestResponse
      # Keys whose values must be double-quoted in a Digest Authorization header.
      # @api private
      QUOTED_KEYS = %w[username realm nonce uri cnonce response opaque].freeze
      private_constant :QUOTED_KEYS

      # qop options this client answers, in preference order.
      #
      # RFC 7616 Section 3.4: the client picks one option from the server's
      # offer, so a multi-value offer is answered with the first supported
      # one, preferring +auth+ over the body-integrity form +auth-int+.
      SUPPORTED_QOPS = %w[auth auth-int].freeze
      private_constant :SUPPORTED_QOPS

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
      # Algorithm selection follows RFC 8760 Section 4.1:
      # - "MD5" / "MD5-sess"          (default; RFC 3261 compatible)
      # - "SHA-256" / "SHA-256-sess"  (RFC 8760)
      # - "SHA-512-256" / "SHA-512-256-sess" (RFC 8760; SHA-512 output truncated to 256 bits)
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
      # @raise [ArgumentError] if the algorithm is not one of the supported
      #   values, or if an explicit +qop+ offer names no supported option
      def self.compute(challenge:, username:, password:, method:, uri:,
                       body: nil, cnonce: nil, nc: nil)
        realm     = challenge["realm"]
        nonce     = challenge["nonce"]
        algorithm = challenge["algorithm"] || "MD5"
        qop       = select_qop(challenge["qop"])

        nc     ||= "00000001"
        cnonce ||= SecureRandom.hex(8)

        ha1 = compute_ha1(username, realm, password, algorithm, nonce, cnonce)
        ha2 = compute_ha2(method, uri, qop, body, algorithm)

        response =
          if qop == "auth" || qop == "auth-int"
            hexdigest(algorithm, "#{ha1}:#{nonce}:#{nc}:#{cnonce}:#{qop}:#{ha2}")
          else
            hexdigest(algorithm, "#{ha1}:#{nonce}:#{ha2}")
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

      # Selects the single qop option to answer with.
      #
      # RFC 7616 Section 3.4: +qop+ is a quoted, comma-separated list of
      # options offered by the server; the client answers with exactly one. An
      # absent +qop+ is the RFC 2069 legacy computation and yields +nil+; an
      # explicit offer with no supported option raises instead of silently
      # downgrading to that legacy computation.
      #
      # The offer may arrive quoted, as the header grammar defines it, or with
      # the quotes already stripped by a challenge parser.
      #
      # @param offered [String, nil] the challenge +qop+ value or list
      # @return [String, nil] +"auth"+, +"auth-int"+, or +nil+
      # @raise [ArgumentError] when an explicit offer names no supported option
      # @api private
      def self.select_qop(offered)
        return nil if offered.nil?

        tokens = offered.to_s.delete_prefix("\"").delete_suffix("\"")
                       .split(",").map { |token| token.strip.downcase }
        selected = SUPPORTED_QOPS.find { |candidate| tokens.include?(candidate) }

        return selected if selected

        raise ArgumentError, "Unsupported digest qop: #{offered.inspect}"
      end
      private_class_method :select_qop

      # @api private
      def self.compute_ha1(username, realm, password, algorithm, nonce, cnonce)
        base = hexdigest(algorithm, "#{username}:#{realm}:#{password}")
        if algorithm.end_with?("-sess")
          hexdigest(algorithm, "#{base}:#{nonce}:#{cnonce}")
        else
          base
        end
      end
      private_class_method :compute_ha1

      # @api private
      def self.compute_ha2(method, uri, qop, body, algorithm = "MD5")
        if qop == "auth-int"
          body_hash = hexdigest(algorithm, body.to_s)
          hexdigest(algorithm, "#{method}:#{uri}:#{body_hash}")
        else
          hexdigest(algorithm, "#{method}:#{uri}")
        end
      end
      private_class_method :compute_ha2

      # Returns the lowercase hex digest of +data+ using the given SIP algorithm name.
      #
      # Supported algorithm names (RFC 8760 Section 4.1):
      # - "MD5", "MD5-sess"
      # - "SHA-256", "SHA-256-sess"
      # - "SHA-512-256", "SHA-512-256-sess"
      #
      # SHA-512-256 produces the first 256 bits (32 bytes / 64 hex chars) of a
      # SHA-512 digest, as defined in FIPS 180-4 Section 5.3.6.
      #
      # @param algorithm [String] SIP digest algorithm name
      # @param data [String] data to hash
      # @return [String] lowercase hex digest
      # @raise [ArgumentError] if the algorithm is unsupported
      # @api private
      def self.hexdigest(algorithm, data)
        case algorithm.upcase
        when "MD5", "MD5-SESS"
          Digest::MD5.hexdigest(data)
        when "SHA-256", "SHA-256-SESS"
          Digest::SHA256.hexdigest(data)
        when "SHA-512-256", "SHA-512-256-SESS"
          # SHA-512/256 per FIPS 180-4: SHA-512 with truncation to 256 bits.
          # OpenSSL provides this as "SHA512-256" on supported platforms.
          # Fall back to taking the first 64 hex chars of SHA-512 otherwise.
          begin
            OpenSSL::Digest.hexdigest("SHA512-256", data)
          rescue OpenSSL::Digest::DigestError
            Digest::SHA512.hexdigest(data)[0, 64]
          end
        else
          raise ArgumentError, "Unsupported digest algorithm: #{algorithm}"
        end
      end
      private_class_method :hexdigest
    end
  end
end
