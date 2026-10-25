# frozen_string_literal: true

require "openssl"

module RSIP
  module Auth
    module Identity
      # Validates STIR/SHAKEN certificate paths and identity authorization.
      #
      # RFC 8226 defines the TN Authorization List and JWT Claim Constraints
      # extensions carried by Secure Telephone Identity certificates.  This
      # validator performs only local X.509 and extension validation; network
      # retrieval of certificates and revocation status belongs to the Agent
      # tier.
      class CertificateValidator
        TN_AUTH_LIST_OID = "1.3.6.1.5.5.7.1.26"
        JWT_CLAIM_CONSTRAINTS_OID = "1.3.6.1.5.5.7.1.27"
        P256_CURVES = %w[prime256v1 secp256r1].freeze
        MAX_CHAIN_BYTES = 4 * 1024 * 1024
        MAX_EXTENSION_BYTES = 1024 * 1024
        MAX_LIST_ENTRIES = 100_000

        EXTENSION_OIDS = {
          "basicConstraints" => "2.5.29.19",
          "keyUsage" => "2.5.29.15",
          "subjectAltName" => "2.5.29.17",
          "subjectKeyIdentifier" => "2.5.29.14",
          "authorityKeyIdentifier" => "2.5.29.35",
          "certificatePolicies" => "2.5.29.32",
          "policyMappings" => "2.5.29.33",
          "policyConstraints" => "2.5.29.36",
          "extKeyUsage" => "2.5.29.37",
          "cRLDistributionPoints" => "2.5.29.31",
          "inhibitAnyPolicy" => "2.5.29.54",
          "nameConstraints" => "2.5.29.30",
          "authorityInfoAccess" => "1.3.6.1.5.5.7.1.1",
          TN_AUTH_LIST_OID => TN_AUTH_LIST_OID,
          JWT_CLAIM_CONSTRAINTS_OID => JWT_CLAIM_CONSTRAINTS_OID
        }.freeze

        SUPPORTED_CRITICAL_OIDS = EXTENSION_OIDS.values.freeze

        # Validates a certificate chain and its authorization for +identity+.
        #
        # @param chain_pem [String] leaf-first PEM certificate chain
        # @param trust_store [OpenSSL::X509::Store, Array<String>] trust anchors
        # @param identity [String, Hash, Array] TN, SIP URI, or PASSporT identity
        # @param now [Integer, Time] validation time
        # @param revocation [RevocationStatus, Hash, Symbol, nil] local status/policy
        # @param authorization [#call, nil] SPC authorization callback
        # @return [VerificationResult]
        def self.validate(chain_pem:, trust_store:, identity:, now:, revocation: nil,
                          authorization: nil)
          new(chain_pem: chain_pem, trust_store: trust_store, identity: identity,
              now: now, revocation: revocation, authorization: authorization).validate
        end

        def initialize(chain_pem:, trust_store:, identity:, now:, revocation:, authorization:)
          @chain_pem = chain_pem
          @trust_store = trust_store
          @identity = identity
          @now = now.is_a?(Time) ? now : Time.at(now.to_i)
          @revocation = revocation
          @authorization = authorization
        end

        # Performs all local certificate and identity checks.
        #
        # @return [VerificationResult]
        def validate
          certificates = parse_chain(@chain_pem)
          return error(:unsupported_certificate, "Certificate chain is empty") if certificates.empty?

          duplicate_result = reject_duplicate_certificates(certificates)
          return duplicate_result if duplicate_result

          leaf = certificates.first
          extension_result = validate_extensions(leaf)
          return extension_result if extension_result

          leaf_result = validate_leaf(leaf)
          return leaf_result if leaf_result

          chain_result = validate_path(certificates)
          return chain_result unless chain_result.nil?

          revocation_result = validate_revocation(leaf, certificates[1])
          return revocation_result unless revocation_result.nil?

          identity_result = validate_identity(certificates, leaf)
          return identity_result unless identity_result.nil?

          VerificationResult.verified(certificate: certificate_name(leaf))
        rescue StandardError
          # Certificate parsing must not expose OpenSSL/ASN.1 implementation
          # details to SIP callers.  The stable code remains suitable for 437.
          error(:unsupported_certificate, "Certificate validation failed")
        end

        private

        def error(code, message)
          VerificationResult.new(valid: false, code: code.to_s, message: message)
        end

        def parse_chain(chain_pem)
          source = chain_pem.to_s
          raise ArgumentError, "certificate chain is too large" if source.bytesize > MAX_CHAIN_BYTES

          blocks = source.scan(/-----BEGIN CERTIFICATE-----.*?-----END CERTIFICATE-----/m)
          raise ArgumentError, "certificate chain is not PEM" if blocks.empty?

          input = source.dup
          blocks.each { |block| input = input.sub(block, "") }
          raise ArgumentError, "certificate chain contains data outside PEM blocks" unless input.strip.empty?

          blocks.map { |block| OpenSSL::X509::Certificate.new(block) }
        end

        def reject_duplicate_certificates(certificates)
          fingerprints = certificates.map { |cert| cert_digest(cert) }
          return nil if fingerprints.uniq.length == fingerprints.length

          error(:unsupported_certificate, "Certificate chain contains duplicate certificates")
        end

        def validate_extensions(certificate)
          seen = {}
          certificate.extensions.each do |extension|
            oid = extension_oid(extension)
            return error(:unsupported_certificate, "Certificate contains duplicate extensions") if seen[oid]

            seen[oid] = true
            if extension.critical? && !SUPPORTED_CRITICAL_OIDS.include?(oid)
              return error(:unknown_critical_extension, "Certificate contains an unknown critical extension")
            end

            if extension.critical? || [TN_AUTH_LIST_OID, JWT_CLAIM_CONSTRAINTS_OID,
                                       "2.5.29.17", "2.5.29.19"].include?(oid)
              decode_extension(extension)
            end
          end
          nil
        rescue OpenSSL::ASN1::ASN1Error, OpenSSL::X509::CertificateError
          error(:unsupported_certificate, "Certificate extension is malformed")
        end

        def validate_leaf(certificate)
          basic_constraints = find_extension(certificate, "2.5.29.19")
          if basic_constraints && basic_constraints_ca?(basic_constraints)
            return error(:ca_leaf, "Certificate leaf is a certificate authority")
          end

          key_usage = find_extension(certificate, "2.5.29.15")
          if key_usage && key_usage.value.to_s.match(/Certificate Sign/i)
            return error(:ca_leaf, "Certificate leaf can sign certificates")
          end

          public_key = certificate.public_key
          unless public_key.is_a?(OpenSSL::PKey::EC) && p256_key?(public_key)
            return error(:wrong_leaf_key, "Certificate leaf must use a P-256 EC public key")
          end

          nil
        rescue OpenSSL::PKey::PKeyError, OpenSSL::X509::CertificateError
          error(:wrong_leaf_key, "Certificate leaf public key is invalid")
        end

        def validate_path(certificates)
          store = build_store(@trust_store)
          return error(:chain_untrusted, "No trust anchors were supplied") unless store

          store.time = @now if store.respond_to?(:time=)
          if store.respond_to?(:purpose=) && OpenSSL::X509.const_defined?(:PURPOSE_ANY)
            store.purpose = OpenSSL::X509::PURPOSE_ANY
          end

          context = OpenSSL::X509::StoreContext.new(store, certificates.first, certificates[1..])
          return nil if context.verify

          map_store_error(context.error)
        rescue OpenSSL::X509::StoreError, OpenSSL::X509::CertificateError
          error(:chain_untrusted, "Certificate chain is not trusted")
        end

        def build_store(trust_store)
          return trust_store if trust_store.is_a?(OpenSSL::X509::Store)

          anchors = trust_store.is_a?(Array) ? trust_store : [trust_store]
          return nil if anchors.empty? || anchors.any?(&:nil?)

          store = OpenSSL::X509::Store.new
          anchors.each do |anchor|
            certificate = anchor.is_a?(OpenSSL::X509::Certificate) ? anchor : OpenSSL::X509::Certificate.new(anchor.to_s)
            store.add_cert(certificate)
          end
          store
        end

        def map_store_error(store_error)
          case store_error
          when OpenSSL::X509::V_ERR_CERT_HAS_EXPIRED,
               OpenSSL::X509::V_ERR_CERT_REVOKED
            error(store_error == OpenSSL::X509::V_ERR_CERT_HAS_EXPIRED ? :certificate_expired : :revoked,
                  store_error == OpenSSL::X509::V_ERR_CERT_HAS_EXPIRED ? "Certificate is expired" : "Certificate is revoked")
          when OpenSSL::X509::V_ERR_CERT_NOT_YET_VALID
            error(:certificate_not_yet_valid, "Certificate is not yet valid")
          else
            error(:chain_untrusted, "Certificate chain is not trusted")
          end
        end

        def validate_identity(_certificates, leaf)
          identities = extract_identities(@identity)
          return error(:certificate_identity_unauthorized, "Identity is missing") if identities.empty?

          constraints = parse_claim_constraints(find_extension(leaf, JWT_CLAIM_CONSTRAINTS_OID))
          constraint_result = enforce_claim_constraints(constraints, @identity)
          return constraint_result unless constraint_result.nil?

          identities.each do |identity|
            if identity[:type] == :uri
              return error(:certificate_identity_unauthorized, "URI is not authorized by subjectAltName") unless uri_authorized?(leaf, identity[:value])
            elsif !tn_authorized?(leaf, identity[:value])
              return error(:certificate_identity_unauthorized, "Telephone number is not authorized")
            end
          end
          nil
        rescue OpenSSL::ASN1::ASN1Error
          error(:unsupported_certificate, "Certificate identity extension is malformed")
        end

        def extract_identities(identity)
          case identity
          when Array
            identity.flat_map { |value| extract_identities(value) }
          when Hash
            hash = stringify_keys(identity)
            if hash.key?("orig") || hash.key?("dest")
              [hash["orig"], hash["dest"]].compact.flat_map { |value| extract_identities(value) }
            elsif hash.key?("tn") || hash.key?("uri")
              key = hash.key?("tn") ? "tn" : "uri"
              normalized_values = []
              Array(hash[key]).each do |value|
                normalized = normalize_identity(key, value)
                normalized_values << normalized if normalized
              end
              normalized_values
            elsif hash.key?("value") && hash.key?("type")
              normalize_identity(hash["type"].to_s, hash["value"])
            else
              []
            end
          else
            normalized = normalize_identity(nil, identity)
            normalized ? [normalized] : []
          end
        end

        def normalize_identity(type, value)
          string = value.to_s.strip
          return nil if string.empty?

          string = string[1..-2] if string.start_with?("<") && string.end_with?(">")

          selected_type = type.to_s.downcase
          selected_type = "uri" if selected_type.empty? && string.match(/\Asips?:/i)
          selected_type = "tn" if selected_type.empty?
          case selected_type
          when "tn"
            tn = canonical_tn(string)
            tn ? { type: :tn, value: tn } : nil
          when "uri"
            uri = normalize_sip_uri(string)
            uri ? { type: :uri, value: uri } : nil
          end
        end

        def canonical_tn(value)
          number = value.to_s.sub(/\A\+/, "")
          return nil unless number.match(/\A[0-9#*]+\z/) && number.length <= 15

          number
        end

        def normalize_sip_uri(value)
          string = value.to_s.strip
          return nil unless string.match(/\Asips?:/i)

          # RFC 3986 Section 3: scheme ":" hier-part [ "?" query ]
          # We extract scheme, userinfo@host:port from the authority component.
          scheme_match = string.match(/\A(sips?):/i)
          return nil unless scheme_match

          scheme = scheme_match[1].downcase

          after_scheme = string[(scheme_match[0].length)..]

          # Remove headers (query portion)
          before_query = after_scheme.split("?").first.to_s

          # Parse authority: [userinfo "@"] host [":" port]
          authority = before_query.sub(%r{\A/}, "") # remove leading slash if present
          user_part = nil
          host_part = authority
          at_index = authority.index("@")
          if at_index
            userinfo = authority[0, at_index]
            return nil if userinfo.include?(":")

            user_part = userinfo
            host_part = authority[(at_index + 1)..]
          end

          # Extract host and port
          port_match = host_part.match(/\A(.+):(\d+)\z/)
          if port_match
            host = port_match[1]
            port = port_match[2].to_i
          else
            host = host_part
            port = nil
          end

          host = host.downcase.sub(/\.\z/, "")
          return nil if host.empty? || host.include?("*")

          { scheme: scheme, host: host, port: normalized_port(scheme, port),
            user: user_part.to_s, raw: string }
        end

        def normalized_port(scheme, port)
          return nil if port.nil? || (scheme == "sip" && port == 5060) || (scheme == "sips" && port == 5061)

          port
        end

        def uri_authorized?(certificate, uri)
          extension = find_extension(certificate, "2.5.29.17")
          return false unless extension

          names = subject_alt_names(extension)
          return false if names.any? { |name| name.include?("*") }

          names.include?(uri[:host])
        end

        def subject_alt_names(extension)
          sequence = decode_extension(extension)
          raise OpenSSL::ASN1::ASN1Error, "subjectAltName is not a sequence" unless sequence.tag == OpenSSL::ASN1::SEQUENCE

          names = []
          sequence.value.each do |general_name|
            next unless general_name.tag_class == :CONTEXT_SPECIFIC && general_name.tag == 2

            value = general_name.value.is_a?(Array) ? general_name.value.first.value : general_name.value
            text = value.to_s
            raise OpenSSL::ASN1::ASN1Error, "non-ASCII DNS name" unless text.ascii_only?

            names << text.downcase.sub(/\.\z/, "")
          end
          names
        end

        def tn_authorized?(certificate, telephone_number)
          extension = find_extension(certificate, TN_AUTH_LIST_OID)
          return false unless extension

          entries = parse_tn_auth_list(extension)
          entries.any? do |entry|
            case entry[:type]
            when :tn
              entry[:value] == telephone_number
            when :range
              range_authorizes?(entry, telephone_number)
            when :spc
              @authorization && @authorization.call(:service_provider_code, entry[:value], telephone_number) == true
            else
              false
            end
          end
        end

        def parse_tn_auth_list(extension)
          sequence = decode_extension(extension)
          raise OpenSSL::ASN1::ASN1Error, "TNAuthList is not a sequence" unless sequence.tag == OpenSSL::ASN1::SEQUENCE
          raise OpenSSL::ASN1::ASN1Error, "TNAuthList is empty" if sequence.value.empty? || sequence.value.length > MAX_LIST_ENTRIES

          sequence.value.map do |entry|
            raise OpenSSL::ASN1::ASN1Error, "TNAuthList entry is malformed" unless entry.tag_class == :CONTEXT_SPECIFIC && entry.value.is_a?(Array) && entry.value.length == 1

            inner = entry.value.first
            case entry.tag
            when 0
              value = ia5_value(inner)
              raise OpenSSL::ASN1::ASN1Error, "empty service provider code" if value.empty?

              { type: :spc, value: value }
            when 1
              parse_tn_range(inner)
            when 2
              { type: :tn, value: canonical_tn(ia5_value(inner)) || raise(OpenSSL::ASN1::ASN1Error, "invalid telephone number") }
            else
              raise OpenSSL::ASN1::ASN1Error, "unknown TNAuthList entry"
            end
          end
        end

        def parse_tn_range(wrapper)
          raise OpenSSL::ASN1::ASN1Error, "TN range is malformed" unless wrapper.tag == OpenSSL::ASN1::SEQUENCE && wrapper.value.length == 2

          start = canonical_tn(ia5_value(wrapper.value[0]))
          count = integer_value(wrapper.value[1])
          raise OpenSSL::ASN1::ASN1Error, "TN range is invalid" unless start && count && count >= 2
          raise OpenSSL::ASN1::ASN1Error, "TN range exceeds number length" if start.include?("#") || start.include?("*") || start.to_i + count > 10**start.length

          { type: :range, start: start, count: count }
        end

        def range_authorizes?(entry, telephone_number)
          return false unless telephone_number.match(/\A\d+\z/) && entry[:start].match(/\A\d+\z/)
          return false unless telephone_number.length == entry[:start].length

          target = telephone_number.to_i
          first = entry[:start].to_i
          last = first + entry[:count].to_i - 1
          target.between?(first, last)
        end

        def parse_claim_constraints(extension)
          return { must_include: [], permitted: {}, excluded: {} } unless extension

          sequence = decode_extension(extension)
          raise OpenSSL::ASN1::ASN1Error, "JWT constraints are not a sequence" unless sequence.tag == OpenSSL::ASN1::SEQUENCE

          constraints = { must_include: [], permitted: {}, excluded: {} }
          sequence.value.each do |entry|
            raise OpenSSL::ASN1::ASN1Error, "JWT constraint tag is malformed" unless entry.tag_class == :CONTEXT_SPECIFIC && entry.value.is_a?(Array) && entry.value.length == 1

            case entry.tag
            when 0
              raise OpenSSL::ASN1::ASN1Error, "duplicate mustInclude" unless constraints[:must_include].empty?

              constraints[:must_include] = parse_claim_names(entry.value.first)
            when 1
              constraints[:permitted] = parse_permitted_values(entry.value.first)
            when 2
              constraints[:excluded] = parse_permitted_values(entry.value.first)
            else
              raise OpenSSL::ASN1::ASN1Error, "unknown JWT constraint form"
            end
          end
          raise OpenSSL::ASN1::ASN1Error, "empty JWT constraints" if constraints.values.all?(&:empty?)

          constraints
        end

        def parse_claim_names(sequence)
          raise OpenSSL::ASN1::ASN1Error, "claim names are malformed" unless sequence.tag == OpenSSL::ASN1::SEQUENCE && !sequence.value.empty?

          sequence.value.map { |name| ia5_value(name) }
        end

        def parse_permitted_values(sequence)
          raise OpenSSL::ASN1::ASN1Error, "permitted values are malformed" unless sequence.tag == OpenSSL::ASN1::SEQUENCE && !sequence.value.empty?

          sequence.value.each_with_object({}) do |entry, output|
            raise OpenSSL::ASN1::ASN1Error, "permitted value entry is malformed" unless entry.tag == OpenSSL::ASN1::SEQUENCE && entry.value.length == 2

            name = ia5_value(entry.value[0])
            values = entry.value[1]
            raise OpenSSL::ASN1::ASN1Error, "permitted values are malformed" unless values.tag == OpenSSL::ASN1::SEQUENCE && !values.value.empty?

            output[name] = values.value.map { |value| utf8_value(value) }
          end
        end

        def enforce_claim_constraints(constraints, identity)
          claims = identity_claims(identity)
          constraints[:must_include].each do |name|
            return error(:claim_constraint_failed, "Required PASSporT claim is absent") unless claims.key?(name)
          end

          [[:permitted, true], [:excluded, false]].each do |kind, permitted|
            constraints[kind].each do |name, expected_values|
              values = claims[name]
              return error(:claim_constraint_failed, "PASSporT claim is absent") if values.nil?

              values = Array(values).map { |value| claim_value(value) }
              matches = values.any? { |value| expected_values.include?(value) }
              return error(:claim_constraint_failed, "PASSporT claim violates certificate constraints") if matches != permitted
            end
          end
          nil
        end

        def identity_claims(identity)
          if identity.is_a?(Hash)
            hash = stringify_keys(identity)
            claims = hash["claims"] || hash
            return claims.each_with_object({}) do |(name, value), output|
              key = name.to_s
              next unless %w[orig dest].include?(key)

              output[key] = Array(value).flat_map { |part| extract_identities(part).map { |item| item[:value].is_a?(Hash) ? item[:value][:raw] : item[:value] } }
            end
          end

          { "orig" => extract_identities(identity).map { |item| item[:value].is_a?(Hash) ? item[:value][:raw] : item[:value] } }
        end

        def claim_value(value)
          value.is_a?(String) ? value : value.to_s
        end

        def parse_tn_range_value(value)
          value.to_i
        end

        def ia5_value(node)
          raise OpenSSL::ASN1::ASN1Error, "expected IA5String" unless node.tag == OpenSSL::ASN1::IA5STRING && node.tag_class == :UNIVERSAL && node.value.to_s.ascii_only?

          node.value.to_s
        end

        def utf8_value(node)
          raise OpenSSL::ASN1::ASN1Error, "expected UTF8String" unless node.tag == OpenSSL::ASN1::UTF8STRING

          node.value.to_s
        end

        def integer_value(node)
          raise OpenSSL::ASN1::ASN1Error, "expected INTEGER" unless node.tag == OpenSSL::ASN1::INTEGER

          node.value.to_i
        end

        def decode_extension(extension)
          outer = OpenSSL::ASN1.decode_all(extension.to_der)
          raise OpenSSL::ASN1::ASN1Error, "extension wrapper is malformed" unless outer.length == 1

          octet = outer.first.value.find { |node| node.tag == OpenSSL::ASN1::OCTET_STRING }
          raise OpenSSL::ASN1::ASN1Error, "extension value is missing" unless octet

          value = octet.value.to_s
          raise OpenSSL::ASN1::ASN1Error, "extension value is too large" if value.bytesize > MAX_EXTENSION_BYTES

          decoded = OpenSSL::ASN1.decode_all(value)
          raise OpenSSL::ASN1::ASN1Error, "extension value is not strict DER" unless decoded.length == 1 && decoded.first.to_der == value

          decoded.first
        end

        def extension_oid(extension)
          EXTENSION_OIDS.fetch(extension.oid.to_s, extension.oid.to_s)
        end

        def find_extension(certificate, oid)
          certificate.extensions.find { |extension| extension_oid(extension) == oid }
        end

        def basic_constraints_ca?(extension)
          sequence = decode_extension(extension)
          raise OpenSSL::ASN1::ASN1Error, "basicConstraints is malformed" unless sequence.tag == OpenSSL::ASN1::SEQUENCE

          ca = sequence.value.find { |node| node.tag == OpenSSL::ASN1::BOOLEAN }
          ca && ca.value == true
        end

        def p256_key?(key)
          curve = key.group.curve_name.to_s.downcase
          P256_CURVES.include?(curve)
        rescue NoMethodError
          false
        end

        def certificate_name(certificate)
          attribute = certificate.subject.to_a.find { |name, _value, _type| name == "CN" }
          attribute && attribute[1]
        end

        def cert_digest(certificate)
          OpenSSL::Digest::SHA256.digest(certificate.to_der)
        end

        def validate_revocation(leaf, issuer)
          policy, status = revocation_policy_and_status(@revocation)
          return nil if policy == :disabled
          return revocation_failure(:revocation_unknown, "Certificate revocation status is unavailable", policy) unless status

          leaf_fp = cert_digest(leaf)
          issuer_fp = nil
          issuer_fp = cert_digest(issuer) if issuer

          if status.respond_to?(:leaf_fingerprint) && status.leaf_fingerprint &&
             status.leaf_fingerprint != leaf_fp
            return revocation_failure(:revocation_unknown, "Revocation status does not cover certificate", policy)
          end
          if status.respond_to?(:issuer_fingerprint) && issuer && status.issuer_fingerprint &&
             status.issuer_fingerprint != issuer_fp
            return revocation_failure(:revocation_unknown, "Revocation status does not cover issuer", policy)
          end

          status_value = status.respond_to?(:status) ? status.status.to_sym : status[:status].to_sym
          return error(:revoked, "Certificate has been revoked") if status_value == :revoked
          return revocation_failure(:revocation_unknown, "Certificate revocation status is unknown", policy) unless status_value == :good

          checked_at = status.respond_to?(:checked_at) ? status.checked_at : status[:checked_at]
          next_update = status.respond_to?(:next_update) ? status.next_update : status[:next_update]
          if checked_at.nil? || next_update.nil? || next_update.to_i <= @now.to_i
            return revocation_failure(:revocation_stale, "Certificate revocation status is stale", policy)
          end

          nil
        end

        def revocation_policy_and_status(value)
          return [:hard_fail, nil] if value.nil?

          if value.is_a?(Hash)
            [normalize_policy(value[:policy] || value["policy"] || :hard_fail),
             value[:status] || value["status"]]
          elsif %i[disabled soft_fail hard_fail].include?(value)
            [value, nil]
          else
            [:hard_fail, value]
          end
        end

        def normalize_policy(policy)
          policy = policy.to_sym
          raise ArgumentError, "invalid revocation policy" unless %i[hard_fail soft_fail disabled].include?(policy)

          policy
        end

        def revocation_failure(code, message, policy)
          return nil if policy == :soft_fail

          error(code, message)
        end

        def stringify_keys(hash)
          hash.each_with_object({}) { |(key, value), output| output[key.to_s] = value }
        end
      end
    end
  end
end
