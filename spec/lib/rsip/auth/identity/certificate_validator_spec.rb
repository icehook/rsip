require "spec_helper"

RSpec.describe RSIP::Auth::Identity::CertificateValidator do
  let(:now) { Time.utc(2026, 1, 1, 12, 0, 0).to_i }
  let(:telephone_number) { "12125551212" }
  let(:certificate_name) { "identity.example.test" }

  def build_certificate(key: OpenSSL::PKey::EC.generate("prime256v1"),
                        name: certificate_name, not_before: now - 3600,
                        not_after: now + 3600, ca_flag: false, extensions: [])
    certificate = OpenSSL::X509::Certificate.new
    certificate.version = 2
    certificate.serial = rand(1..2**31)
    certificate.subject = OpenSSL::X509::Name.parse("/CN=#{name}")
    certificate.issuer = certificate.subject
    certificate.public_key = key
    certificate.not_before = Time.at(not_before)
    certificate.not_after = Time.at(not_after)

    extension_factory = OpenSSL::X509::ExtensionFactory.new
    extension_factory.subject_certificate = certificate
    extension_factory.issuer_certificate = certificate
    certificate.add_extension(
      extension_factory.create_extension("basicConstraints", "CA:#{ca_flag ? 'TRUE' : 'FALSE'}", true)
    )
    extensions.each { |extension| certificate.add_extension(extension) }
    certificate.sign(key, OpenSSL::Digest.new("SHA256"))

    { certificate: certificate, key: key }
  end

  def tn_auth_list(*numbers)
    entries = numbers.map do |number|
      OpenSSL::ASN1::ASN1Data.new(
        [OpenSSL::ASN1::IA5String.new(number)], 2, :CONTEXT_SPECIFIC
      )
    end
    sequence = OpenSSL::ASN1::Sequence.new(entries)
    OpenSSL::X509::Extension.new(
      RSIP::Auth::Identity::CertificateValidator::TN_AUTH_LIST_OID,
      sequence.to_der,
      false
    )
  end

  def subject_alt_name(host)
    extension_factory = OpenSSL::X509::ExtensionFactory.new
    extension_factory.create_extension("subjectAltName", "DNS:#{host}", false)
  end

  def unknown_critical_extension
    OpenSSL::X509::Extension.new(
      "1.2.3.4.5",
      OpenSSL::ASN1::Null.new(nil).to_der,
      true
    )
  end

  def trust_store(certificate)
    store = OpenSSL::X509::Store.new
    store.add_cert(certificate)
    store
  end

  def validate(fixture, identity:, revocation: :disabled)
    described_class.validate(
      chain_pem: fixture[:certificate].to_pem,
      trust_store: trust_store(fixture[:certificate]),
      identity: identity,
      now: now,
      revocation: revocation
    )
  end

  def revocation_status(status)
    RSIP::Auth::Identity::RevocationStatus.new(
      status: status,
      checked_at: now - 1,
      next_update: now + 3600,
      source: :caller
    )
  end

  describe ".validate" do
    it "verifies a self-signed P-256 leaf authorizing a matching TN" do
      fixture = build_certificate(extensions: [tn_auth_list(telephone_number)])

      result = validate(fixture, identity: telephone_number)

      expect(result.valid).to be(true)
      expect(result.code).to eq("verified")
    end

    it "rejects a TN not covered by the TNAuthList" do
      fixture = build_certificate(extensions: [tn_auth_list(telephone_number)])

      result = validate(fixture, identity: "12125551213")

      expect(result.valid).to be(false)
      expect(result.code).to eq("certificate_identity_unauthorized")
    end

    it "rejects an expired certificate" do
      fixture = build_certificate(
        not_before: now - 7200,
        not_after: now - 3600,
        extensions: [tn_auth_list(telephone_number)]
      )

      result = validate(fixture, identity: telephone_number)

      expect(result.valid).to be(false)
      expect(result.code).to eq("certificate_expired")
    end

    it "rejects an empty certificate chain" do
      result = described_class.validate(
        chain_pem: "",
        trust_store: OpenSSL::X509::Store.new,
        identity: telephone_number,
        now: now,
        revocation: :disabled
      )

      expect(result.valid).to be(false)
      expect(result.code).to eq("unsupported_certificate")
    end

    it "rejects a non-PEM certificate chain" do
      result = described_class.validate(
        chain_pem: "not a PEM certificate",
        trust_store: OpenSSL::X509::Store.new,
        identity: telephone_number,
        now: now,
        revocation: :disabled
      )

      expect(result.valid).to be(false)
      expect(result.code).to eq("unsupported_certificate")
    end

    it "rejects a leaf with an RSA public key" do
      fixture = build_certificate(
        key: OpenSSL::PKey::RSA.new(2048),
        extensions: [tn_auth_list(telephone_number)]
      )

      result = validate(fixture, identity: telephone_number)

      expect(result.valid).to be(false)
      expect(result.code).to eq("wrong_leaf_key")
    end

    it "rejects a certificate authority leaf" do
      fixture = build_certificate(
        ca_flag: true,
        extensions: [tn_auth_list(telephone_number)]
      )

      result = validate(fixture, identity: telephone_number)

      expect(result.valid).to be(false)
      expect(result.code).to eq("ca_leaf")
    end

    it "rejects a leaf with an unknown critical extension" do
      fixture = build_certificate(
        extensions: [tn_auth_list(telephone_number), unknown_critical_extension]
      )

      result = validate(fixture, identity: telephone_number)

      expect(result.valid).to be(false)
      expect(result.code).to eq("unknown_critical_extension")
    end

    it "hard-fails when revocation status is missing" do
      fixture = build_certificate(extensions: [tn_auth_list(telephone_number)])

      result = validate(
        fixture,
        identity: telephone_number,
        revocation: { policy: :hard_fail }
      )

      expect(result.valid).to be(false)
      expect(result.code).to eq("revocation_unknown")
    end

    it "soft-fails when revocation status is missing" do
      fixture = build_certificate(extensions: [tn_auth_list(telephone_number)])

      result = validate(
        fixture,
        identity: telephone_number,
        revocation: { policy: :soft_fail }
      )

      expect(result.valid).to be(true)
      expect(result.code).to eq("verified")
    end

    it "passes when revocation checking is disabled" do
      fixture = build_certificate(extensions: [tn_auth_list(telephone_number)])

      result = validate(fixture, identity: telephone_number, revocation: :disabled)

      expect(result.valid).to be(true)
      expect(result.code).to eq("verified")
    end

    it "passes with a current good revocation status" do
      fixture = build_certificate(extensions: [tn_auth_list(telephone_number)])

      result = validate(
        fixture,
        identity: telephone_number,
        revocation: revocation_status(:good)
      )

      expect(result.valid).to be(true)
      expect(result.code).to eq("verified")
    end

    it "rejects a revoked certificate" do
      fixture = build_certificate(extensions: [tn_auth_list(telephone_number)])

      result = validate(
        fixture,
        identity: telephone_number,
        revocation: revocation_status(:revoked)
      )

      expect(result.valid).to be(false)
      expect(result.code).to eq("revoked")
    end

    it "verifies a URI identity authorized by a matching DNS SAN" do
      fixture = build_certificate(extensions: [subject_alt_name("example.com")])

      result = validate(fixture, identity: "sip:alice@example.com")

      expect(result.valid).to be(true)
      expect(result.code).to eq("verified")
    end

    it "rejects a URI identity when the DNS SAN does not match" do
      fixture = build_certificate(extensions: [subject_alt_name("other.example.com")])

      result = validate(fixture, identity: "sip:alice@example.com")

      expect(result.valid).to be(false)
      expect(result.code).to eq("certificate_identity_unauthorized")
    end
  end
end
