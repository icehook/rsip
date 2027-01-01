# frozen_string_literal: true

require "ipaddr"
require "net/http"
require "openssl"
require "resolv"
require "uri"

require "rsip/exceptions"
require "rsip/auth/identity/revocation_status"

module RSIP
  class Agent
    module Identity
      # Retrieves STIR/SHAKEN certificate chains and revocation status via HTTPS.
      #
      # Uses Net::HTTP with DNS pinning for SSRF protection: every request target
      # is resolved via Resolv before connecting; loopback, private, link-local,
      # multicast, unspecified, and reserved addresses are rejected unless the
      # exact hostname is in +allowed_private_hosts+.  The connection is pinned
      # to one validated resolved address while the original hostname is retained
      # for SNI and TLS certificate verification (DNS rebinding mitigation).
      #
      # Revocation discovery: OCSP responder and CRL endpoints are extracted from
      # the fetched certificate.  OCSP is preferred; CRL is fallback.  Policy
      # choices (hard_fail, soft_fail, disabled) control whether an unreachable
      # or unknown revocation status causes an error.
      class CredentialFetcher
        OCSP_ACCESS_METHOD = "1.3.6.1.5.5.7.48.1"
        AUTHORITY_INFO_ACCESS_OID = "1.3.6.1.5.5.7.1.1"
        CRL_DISTRIBUTION_POINTS_OID = "2.5.29.31"

        CRL_VALIDITY_CUSHION = 300 # 5 min slack for clock skew

        # Accepted content types for certificate downloads.
        CERT_CONTENT_TYPES = %w[
          application/pkix-cert
          application/x-x509-ca-cert
          application/x-pem-file
          application/pkcs7-mime
          application/x-pkcs7-certificates
        ].freeze

        # RFC 5735 / RFC 6890 reserved blocks, including IPv6.
        RESERVED_NETWORKS = [
          IPAddr.new("0.0.0.0/8"),
          IPAddr.new("::/128"),
          IPAddr.new("::1/128"),
          IPAddr.new("::/96"),
          IPAddr.new("::ffff:0:0/96"),
          IPAddr.new("64:ff9b::/96"),
          IPAddr.new("64:ff9b:1::/48"),
          IPAddr.new("100::/64"),
          IPAddr.new("2001:db8::/32"),
          IPAddr.new("2002::/16"),
          IPAddr.new("3fff::/20"),
          IPAddr.new("fc00::/7"),
          IPAddr.new("fe80::/10"),
          IPAddr.new("ff00::/8"),
          IPAddr.new("10.0.0.0/8"),
          IPAddr.new("100.64.0.0/10"),
          IPAddr.new("127.0.0.0/8"),
          IPAddr.new("169.254.0.0/16"),
          IPAddr.new("172.16.0.0/12"),
          IPAddr.new("192.0.0.0/24"),
          IPAddr.new("192.0.2.0/24"),
          IPAddr.new("192.168.0.0/16"),
          IPAddr.new("198.18.0.0/15"),
          IPAddr.new("198.51.100.0/24"),
          IPAddr.new("203.0.113.0/24"),
          IPAddr.new("224.0.0.0/4"),
          IPAddr.new("240.0.0.0/4"),
          IPAddr.new("255.255.255.255/32")
        ].freeze

        # Bytes requested per read when streaming a response body.
        BODY_CHUNK_BYTES = 16_384

        # IPv6 prefixes that carry an embedded IPv4 address.
        IPV4_EMBEDDING_PREFIXES = [
          IPAddr.new("::/96"),
          IPAddr.new("::ffff:0:0/96"),
          IPAddr.new("64:ff9b::/96")
        ].freeze
        private_constant :IPV4_EMBEDDING_PREFIXES

        # HTTP body decodings that are refused rather than decoded.
        COMPRESSED_ENCODINGS = %w[gzip x-gzip deflate compress].freeze
        private_constant :COMPRESSED_ENCODINGS

        # A credential bundle returned by {CredentialFetcher#fetch}.
        class CredentialBundle
          attr_reader :certificate_chain_pem, :revocation_status

          def initialize(certificate_chain_pem:, revocation_status:)
            @certificate_chain_pem = certificate_chain_pem.to_s.dup.freeze
            @revocation_status = revocation_status
            freeze
          end
        end

        # @param allowed_private_hosts [Array<String>] exact DNS names allowed
        #   to resolve to private IPs
        # @param open_timeout [Numeric] TCP connection timeout in seconds
        # @param read_timeout [Numeric] TLS read timeout in seconds
        # @param max_bytes [Integer] maximum response body size
        # @param cache_ttl [Numeric] successful credential cache lifetime
        # @param revocation_policy [Symbol] :hard_fail, :soft_fail, or :disabled
        def initialize(allowed_private_hosts: [], open_timeout: 3, read_timeout: 5,
                       max_bytes: 1_048_576, cache_ttl: 300,
                       revocation_policy: :hard_fail)
          @allowed_private_hosts = _normalize_allowed_hosts(allowed_private_hosts)
          @open_timeout = _positive_number(open_timeout, "open_timeout")
          @read_timeout = _positive_number(read_timeout, "read_timeout")
          @max_bytes = _positive_integer(max_bytes, "max_bytes")
          @cache_ttl = _positive_number(cache_ttl, "cache_ttl")
          @revocation_policy = _normalize_policy(revocation_policy)
          @cache = {}
          @cache_mutex = Mutex.new
        end

        # Fetches a certificate chain and revocation status for a URL.
        #
        # @param url [String] HTTPS URL to fetch
        # @param now [Time] current time for cache and revocation windows
        # @param revocation_status [RevocationStatus, nil] caller-supplied status
        # @return [CredentialBundle]
        # @raise [RSIP::SIPError] on retrieval or validation failure
        def fetch(url, now: Time.now, revocation_status: nil)
          current_time = now.is_a?(Time) ? now : Time.at(now.to_i)
          normalized = _normalize_url(url)

          cached = _cache_get(normalized)
          return copy_bundle(cached) if cached

          bundle = _fetch_bundle(normalized, current_time, revocation_status)
          expiry = _cache_expiry(bundle, current_time)
          _cache_set(normalized, bundle, expiry)
          bundle
        end

        private

        def _fetch_bundle(parsed_url, current_time, caller_status)
          chain = _fetch_chain(parsed_url)
          leaf = chain.first

          status = caller_status || _fetch_revocation(leaf, chain[1], parsed_url.host, current_time)

          CredentialBundle.new(
            certificate_chain_pem: chain.map(&:to_pem).join,
            revocation_status: status
          )
        end

        # --- HTTPS fetch via Net::HTTP with DNS pinning ---

        def _fetch_chain(parsed_url)
          host = parsed_url.host
          path = parsed_url.path.to_s
          path = "/" if path.empty?

          address = _resolve_pinned(host)
          body = _https_get(address, host, path, CERT_CONTENT_TYPES)

          certificates = _parse_certificates(body)
          raise RSIP::SIPError, "No certificates found in response" if certificates.empty?

          chain = _order_chain(certificates)
          raise RSIP::SIPError, "Certificate chain is empty" if chain.empty?

          chain
        end

        def _resolve_pinned(host)
          addresses = Resolv.getaddresses(host.to_s)
          if addresses.empty?
            raise RSIP::SIPError,
                  "Could not resolve credential host: #{host}"
          end

          allowed = @allowed_private_hosts.include?(host.downcase)
          # RFC 8224 / SSRF hardening: an answer set containing ANY reserved
          # address is treated as untrusted (DNS rebinding can interleave a
          # private address with a public one).  We do not filter answers;
          # we either accept the whole answer set for an explicitly allowed
          # host or reject the resolution outright.
          if addresses.any? { |addr| _reserved?(addr) }
            unless allowed
              raise RSIP::SIPError,
                    "Credential host resolves to a reserved/private address: #{host}"
            end

            safe = addresses.reject { |addr| _reserved?(addr) }
            return safe.first if safe.first

            # All answers are reserved but the host is explicitly allowed:
            # use the first answer, which the operator opted into.
            return addresses.first
          end

          addresses.first
        end

        # Reports whether an address is reserved or private, including IPv4
        # addresses embedded in IPv6 answers.
        #
        # @param addr [String] resolved address
        # @return [Boolean]
        def _reserved?(addr)
          ip = IPAddr.new(addr.to_s)
          embedded = _embedded_ipv4(ip)
          return _network_match?(embedded) if embedded

          _network_match?(ip)
        rescue IPAddr::InvalidAddressError
          true
        end

        # @api private
        def _network_match?(ip)
          RESERVED_NETWORKS.any? { |net| net.include?(ip) }
        end

        # Extracts the IPv4 address carried by an IPv4-mapped, IPv4-compatible,
        # or NAT64 address.
        #
        # @param ip [IPAddr] parsed address
        # @return [IPAddr, nil]
        # @api private
        def _embedded_ipv4(ip)
          return unless ip.ipv6?
          return unless IPV4_EMBEDDING_PREFIXES.any? { |prefix| prefix.include?(ip) }

          IPAddr.new_ntoh(ip.hton.byteslice(12, 4))
        end

        def _https_get(address, host, path, accepted_types)
          uri = URI("https://#{host}#{path}")

          # Net::HTTP: pass the DNS hostname as the address so SNI and
          # certificate hostname verification use the real name; connect
          # to the pinned IP via :ipaddr to prevent DNS rebinding between
          # resolution and connection.
          Net::HTTP.start(
            host,
            443,
            :open_timeout => @open_timeout,
            :read_timeout => @read_timeout,
            :use_ssl => true,
            :verify_mode => OpenSSL::SSL::VERIFY_PEER,
            :verify_hostname => true,
            :ipaddr => address
          ) do |http|
            http.set_debug_output(nil)

            request = Net::HTTP::Get.new(uri.request_uri)
            request["Host"] = host
            request["Accept"] = accepted_types.join(", ")
            request["User-Agent"] = "rsip-identity/1.0"

            # Disable redirect following
            response = http.request(request)

            # Check content type
            content_type = response["Content-Type"].to_s.downcase.split(";", 2).first.strip
            unless accepted_types.any? do |t|
              content_type.include?(t.split("/").last) ||
              content_type == t
            end
              raise RSIP::SIPError,
                    "Unsupported credential content type: #{content_type}"
            end

            # Reject compressed body encodings
            _reject_compressed!(response, "Credential endpoint")

            # Reject redirects
            if response.is_a?(Net::HTTPRedirection)
              raise RSIP::SIPError,
                    "Credential endpoint returned a redirect"
            end

            # Check status
            unless response.is_a?(Net::HTTPOK)
              raise RSIP::SIPError,
                    "Credential endpoint returned HTTP #{response.code}"
            end

            _read_body_limited(response, "Credential")
          end
        rescue Net::OpenTimeout, Net::ReadTimeout, EOFError, # rubocop:disable Lint/ShadowedException
               OpenSSL::SSL::SSLError, SocketError, SystemCallError, IOError => e
          raise RSIP::SIPError,
                "Credential endpoint unreachable: #{e.message}"
        end

        # Refuses a response whose streamed body is compressed, so the size
        # limit applies to the decoded bytes rather than to a compressed
        # expansion.
        #
        # @param response [Net::HTTPResponse]
        # @param label [String] message prefix for errors
        # @raise [RSIP::SIPError] when the response declares compression
        def _reject_compressed!(response, label)
          declared = [response["Transfer-Encoding"], response["Content-Encoding"]].join(" ").downcase
          return unless COMPRESSED_ENCODINGS.any? { |name| declared.include?(name) }

          raise RSIP::SIPError, "#{label} returned compressed response"
        end

        # Reads a response body in bounded chunks, refusing a response whose
        # declared length already exceeds +@max_bytes+ and aborting the read as
        # soon as the streamed body crosses that limit.
        #
        # @param response [Net::HTTPResponse]
        # @param label [String] message prefix for errors
        # @return [String] body
        # @raise [RSIP::SIPError] when the body exceeds the limit
        def _read_body_limited(response, label)
          declared_length = response["Content-Length"].to_s.strip
          if declared_length.match?(/\A\d+\z/) && declared_length.to_i > @max_bytes
            raise RSIP::SIPError, "#{label} response body exceeds maximum size"
          end

          streamed = "".b
          response.read_body(BODY_CHUNK_BYTES) do |chunk|
            streamed << chunk
            if streamed.bytesize > @max_bytes
              raise RSIP::SIPError, "#{label} response body exceeds maximum size"
            end
          end

          streamed
        end

        # --- Certificate parsing and chain ordering ---

        def _parse_certificates(body)
          # Try PEM
          pems = body.scan(/-----BEGIN CERTIFICATE-----.*?-----END CERTIFICATE-----/m)
          return pems.map { |pem| OpenSSL::X509::Certificate.new(pem) } unless pems.empty?

          # Try DER
          begin
            return [OpenSSL::X509::Certificate.new(body)]
          rescue OpenSSL::X509::CertificateError
            # Try PKCS7
          end

          # Try PKCS7
          begin
            pkcs7 = OpenSSL::PKCS7.new(body)
            return pkcs7.certificates if pkcs7.certificates && !pkcs7.certificates.empty?
          rescue OpenSSL::PKCS7::PKCS7Error
            # Not PKCS7 either
          end

          raise RSIP::SIPError,
                "Credential response is not a recognized certificate format"
        end

        def _order_chain(certificates)
          # Dedup by fingerprint
          seen = {}
          unique = []
          certificates.each do |cert|
            fp = OpenSSL::Digest::SHA256.digest(cert.to_der)
            next if seen[fp]

            seen[fp] = true
            unique << cert
          end

          # RFC 8224 Section 10.2: the fetched chain must be leaf-first so the
          # caller can validate the leaf and walk toward the trust anchor.
          # Order by issuer relationship: the leaf is the certificate that
          # issues no other certificate in the set; each next certificate is
          # the issuer of the previous one.
          by_subject = {}
          unique.each { |cert| by_subject[cert.subject.to_s] = cert }

          leaf = unique.find do |cert|
            cert_subject = cert.subject.to_s
            unique.none? { |other| other.issuer.to_s == cert_subject && other != cert }
          end || unique.first

          ordered = [leaf]
          seen_certs = { leaf.object_id => true }
          while ordered.length < unique.length
            current = ordered.last
            issuer = by_subject[current.issuer.to_s]
            break if issuer.nil? || seen_certs[issuer.object_id]

            ordered << issuer
            seen_certs[issuer.object_id] = true
          end

          # Append any certificates not reachable by issuer walk (e.g., extra
          # cross-signed intermediates) to preserve them for validation.
          unique.each do |cert|
            ordered << cert unless seen_certs[cert.object_id]
          end

          ordered
        end

        # --- Revocation (OCSP / CRL) ---

        def _fetch_revocation(leaf, issuer, host, current_time)
          policy = @revocation_policy
          return nil if policy == :disabled

          # Try caller-supplied first (already handled in fetch)
          # Try OCSP
          ocsp_url = _discover_ocsp_url(leaf)
          if ocsp_url
            begin
              status = _query_ocsp(leaf, issuer, ocsp_url, host, current_time)
              return status if status
            rescue RSIP::SIPError
              # Fall through to CRL
            end
          end

          # Try CRL
          crl_url = _discover_crl_url(leaf)
          if crl_url
            begin
              status = _query_crl(leaf, crl_url, host, current_time, issuer)
              return status if status
            rescue RSIP::SIPError
              # Fall through
            end
          end

          # No revocation info available
          case policy
          when :hard_fail
            raise RSIP::SIPError, "Certificate revocation status is unavailable"
          when :soft_fail
            RSIP::Auth::Identity::RevocationStatus.new(
              status: :unknown,
              source: :none,
              checked_at: current_time.to_i,
              next_update: nil
            )
          end
        end

        def _discover_ocsp_url(certificate)
          aia_ext = certificate.extensions.find do |ext|
            ext.oid == AUTHORITY_INFO_ACCESS_OID
          end
          return nil unless aia_ext

          der = OpenSSL::ASN1.decode(aia_ext.to_der)
          sequence = der.value.find { |v| v.tag == OpenSSL::ASN1::SEQUENCE }
          return nil unless sequence

          sequence.value.each do |desc|
            next unless desc.tag_class == :CONTEXT_SPECIFIC &&
                        desc.tag.zero? &&
                        desc.value.is_a?(Array) &&
                        desc.value.length == 1

            access_desc = desc.value.first
            next unless access_desc.respond_to?(:value) &&
                        access_desc.value.is_a?(Array)

            method_oid = begin
              access_desc.value[0].value
            rescue StandardError
              nil
            end
            next unless method_oid == OCSP_ACCESS_METHOD

            loc = begin
              access_desc.value[1]
            rescue StandardError
              nil
            end
            next unless loc &&
                        loc.tag_class == :CONTEXT_SPECIFIC &&
                        loc.tag == 6

            begin
              return loc.value
            rescue StandardError
              nil
            end
          end

          nil
        end

        def _discover_crl_url(certificate)
          cdp_ext = certificate.extensions.find do |ext|
            ext.oid == CRL_DISTRIBUTION_POINTS_OID
          end
          return nil unless cdp_ext
          return nil unless cdp_ext.value

          # Parse URI from CDP extension value string
          uris = cdp_ext.value.scan(%r{URI:(https://[^\s]+)}i)
          uris.flatten.first
        end

        def _query_ocsp(leaf, issuer, ocsp_url, host, _current_time)
          uri = URI.parse(ocsp_url)
          return nil unless uri.scheme == "https"

          _validate_credential_url(uri, host)

          # Build OCSP request
          cert_id = OpenSSL::OCSP::CertificateId.new(
            leaf, issuer
          )
          request = OpenSSL::OCSP::Request.new
          request.add_certid(cert_id)

          # Add nonce
          nonce = OpenSSL::OCSP::BasicResponse.create_nonce
          request.add_nonce(nonce) if nonce

          # POST to OCSP responder
          ocsp_host = uri.host
          ocsp_path = uri.path
          ocsp_path = "/" if ocsp_path.empty?

          ocsp_address = _resolve_pinned(ocsp_host)
          body = _https_post_bytes(ocsp_address, ocsp_host, ocsp_path,
                                   request.to_der, "application/ocsp-request")

          # Parse response
          basic_resp = OpenSSL::OCSP::BasicResponse.new(body)
          resp = OpenSSL::OCSP::Response.new(body)

          # Verify response signature
          store = OpenSSL::X509::Store.new
          store.add_cert(leaf)
          store.add_cert(issuer) if issuer
          unless basic_resp.verify([], store)
            raise RSIP::SIPError, "OCSP response signature is invalid"
          end

          # Check nonce
          resp_nonce = resp.nonce
          if nonce && resp_nonce && nonce != resp_nonce
            raise RSIP::SIPError, "OCSP response nonce does not match"
          end

          # Find our certificate status
          single_resp = basic_resp.find_response(cert_id)
          unless single_resp
            raise RSIP::SIPError,
                  "OCSP response does not cover the requested certificate"
          end

          status_val = single_resp.cert_status
          produced_at = begin
            single_resp.produced_at.to_i
          rescue StandardError
            nil
          end
          begin
            single_resp.this_update.to_i
          rescue StandardError
            nil
          end
          next_update = begin
            single_resp.next_update.to_i
          rescue StandardError
            nil
          end

          status = case status_val
                   when OpenSSL::OCSP::V_CERTSTATUS_GOOD then :good
                   when OpenSSL::OCSP::V_CERTSTATUS_REVOKED then :revoked
                   else :unknown
                   end

          RSIP::Auth::Identity::RevocationStatus.new(
            status: status,
            checked_at: produced_at || Time.now.to_i,
            next_update: next_update,
            source: :ocsp,
            reason: status == :revoked ? "revoked by CA" : nil
          )
        rescue OpenSSL::OCSP::OCSPError, OpenSSL::X509::CertificateError => e
          raise RSIP::SIPError, "OCSP error: #{e.message}"
        end

        def _query_crl(leaf, crl_url, host, current_time, issuer = nil)
          uri = URI.parse(crl_url)
          return nil unless uri.scheme == "https"

          _validate_credential_url(uri, host)

          crl_host = uri.host
          crl_path = uri.path
          crl_path = "/" if crl_path.empty?

          crl_address = _resolve_pinned(crl_host)
          body = _https_get(crl_address, crl_host, crl_path,
                            ["application/pkix-crl", "application/x-pkcs7-crl",
                             "application/pkcs7-mime"])

          crl = OpenSSL::X509::CRL.new(body)

          # Verify CRL signature against the issuer's public key
          signer_key = issuer ? issuer.public_key : leaf.public_key
          unless crl.verify(signer_key)
            raise RSIP::SIPError, "CRL signature does not match the issuer"
          end

          # Check CRL issuer name matches the expected issuer
          crl_issuer = crl.issuer.to_s
          expected_issuer = (issuer || leaf).subject.to_s
          if crl_issuer != expected_issuer
            raise RSIP::SIPError, "CRL issuer does not match the certificate issuer"
          end

          # Check CRL validity window
          now = current_time.to_i
          last_update = begin
            crl.last_update.to_i
          rescue StandardError
            nil
          end
          next_update = begin
            crl.next_update.to_i
          rescue StandardError
            nil
          end

          if last_update && now < last_update
            raise RSIP::SIPError, "CRL is not yet valid"
          end
          if next_update && now > next_update
            raise RSIP::SIPError, "CRL has expired"
          end

          # Check if leaf serial is revoked
          leaf_serial = leaf.serial.to_s
          revoked = crl.revoked.any? { |r| r.serial.to_s == leaf_serial }

          if revoked
            return RSIP::Auth::Identity::RevocationStatus.new(
              status: :revoked,
              checked_at: current_time.to_i,
              next_update: next_update,
              source: :crl,
              reason: "CRL lists certificate serial as revoked"
            )
          end

          RSIP::Auth::Identity::RevocationStatus.new(
            status: :good,
            checked_at: current_time.to_i,
            next_update: next_update,
            source: :crl
          )
        rescue OpenSSL::X509::CRLError => e
          raise RSIP::SIPError, "CRL error: #{e.message}"
        end

        def _https_post_bytes(address, host, path, body_bytes, content_type)
          uri = URI("https://#{host}#{path}")

          # Same hostname-as-address + pinned-IP pattern as _https_get.
          Net::HTTP.start(
            host,
            443,
            :open_timeout => @open_timeout,
            :read_timeout => @read_timeout,
            :use_ssl => true,
            :verify_mode => OpenSSL::SSL::VERIFY_PEER,
            :verify_hostname => true,
            :ipaddr => address
          ) do |http|
            http.set_debug_output(nil)

            request = Net::HTTP::Post.new(uri.request_uri)
            request["Host"] = host
            request["Content-Type"] = content_type
            request["Content-Length"] = body_bytes.bytesize.to_s
            request["User-Agent"] = "rsip-identity/1.0"
            request.body = body_bytes

            response = http.request(request)

            unless response.is_a?(Net::HTTPOK)
              raise RSIP::SIPError,
                    "OCSP responder returned HTTP #{response.code}"
            end

            _read_body_limited(response, "OCSP")
          end
        rescue Net::OpenTimeout, Net::ReadTimeout, EOFError, # rubocop:disable Lint/ShadowedException
               OpenSSL::SSL::SSLError, SocketError, SystemCallError, IOError => e
          raise RSIP::SIPError,
                "OCSP responder unreachable: #{e.message}"
        end

        # --- URL validation ---

        def _normalize_url(url)
          uri = URI.parse(url.to_s)
          _validate_credential_url(uri, nil)
          uri
        end

        def _validate_credential_url(uri, _request_host)
          unless uri.is_a?(URI::HTTPS)
            raise RSIP::SIPError, "Credential URL must be HTTPS"
          end

          host = uri.host.to_s.downcase
          raise RSIP::SIPError, "Credential URL requires an explicit host" if host.empty?

          if uri.port && uri.port != 443
            raise RSIP::SIPError,
                  "Credential URL port must be 443"
          end

          if uri.userinfo
            raise RSIP::SIPError,
                  "Credential URL must not contain userinfo"
          end

          return unless uri.fragment

          raise RSIP::SIPError,
                "Credential URL must not contain a fragment"
        end

        # --- Caching ---

        def _cache_key(url)
          url.to_s.downcase
        end

        # Maximum number of cached credential bundles.  The cache is bounded
        # because each entry holds a full certificate chain: an unbounded
        # cache over attacker-chosen x5u hostnames would exhaust memory.
        MAX_CACHE_ENTRIES = 1_024

        def _cache_get(url)
          @cache_mutex.synchronize do
            _cache_prune_if_oversized
            entry = @cache[_cache_key(url)]
            return nil unless entry

            if entry[:expires_at] && entry[:expires_at] < Time.now
              @cache.delete(_cache_key(url))
              return nil
            end

            entry[:bundle]
          end
        end

        def _cache_set(url, bundle, expires_at)
          @cache_mutex.synchronize do
            _cache_prune_if_oversized
            @cache[_cache_key(url)] = {
              :bundle => bundle,
              :expires_at => expires_at
            }
          end
        end

        # Drops expired entries first; when still oversized, evicts the
        # soonest-expiring entries until the cache is within the bound.
        def _cache_prune_if_oversized
          now = Time.now
          @cache.delete_if { |_key, entry| entry[:expires_at] && entry[:expires_at] < now }
          return if @cache.size < MAX_CACHE_ENTRIES

          ordered = @cache.sort_by { |_key, entry| entry[:expires_at] || Time.now + Float::INFINITY }
          excess = @cache.size - MAX_CACHE_ENTRIES + 1
          # rubocop:disable Style/HashEachMethods -- ordered is an Array of pairs, not a Hash
          ordered.take(excess).each { |key, _entry| @cache.delete(key) }
          # rubocop:enable Style/HashEachMethods
        end

        def _cache_expiry(bundle, current_time)
          expiry = current_time.to_i + @cache_ttl

          # Use leaf certificate notAfter as bound
          leaf_pem = bundle.certificate_chain_pem[/-----BEGIN CERTIFICATE-----.*?-----END CERTIFICATE-----/m]
          if leaf_pem
            leaf = OpenSSL::X509::Certificate.new(leaf_pem)
            not_after = leaf.not_after.to_i
            expiry = not_after if not_after < expiry
          end

          # Use revocation next_update as bound
          rs = bundle.revocation_status
          if rs&.next_update&.positive? && (rs.next_update < expiry)
            expiry = rs.next_update
          end

          Time.at(expiry)
        end

        def copy_bundle(bundle)
          CredentialBundle.new(
            certificate_chain_pem: bundle.certificate_chain_pem,
            revocation_status: bundle.revocation_status
          )
        end

        # --- Validation helpers ---

        def _normalize_allowed_hosts(hosts)
          Array(hosts).map do |h|
            h = h.to_s.strip.downcase
            if h.empty?
              raise RSIP::SIPError, "allowed_private_hosts contains an empty entry"
            end
            if h.include?("*")
              raise RSIP::SIPError,
                    "allowed_private_hosts does not support wildcards: #{h}"
            end
            begin
              IPAddr.new(h)
              raise RSIP::SIPError,
                    "allowed_private_hosts requires DNS names, not IPs: #{h}"
            rescue IPAddr::InvalidAddressError
              # Valid DNS name (not an IP)
            end
            h
          end
        end

        def _positive_number(val, name)
          v = val.to_f
          raise RSIP::SIPError, "#{name} must be positive" if v <= 0

          v
        end

        def _positive_integer(val, name)
          v = val.to_i
          raise RSIP::SIPError, "#{name} must be a positive integer" if v <= 0

          v
        end

        def _normalize_policy(policy)
          sym = policy.to_sym
          unless %i[hard_fail soft_fail disabled].include?(sym)
            raise RSIP::SIPError, "Unsupported revocation policy: #{policy}"
          end

          sym
        end
      end
    end
  end
end
