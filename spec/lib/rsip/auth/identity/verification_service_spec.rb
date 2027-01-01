require "spec_helper"

RSpec.describe RSIP::Auth::Identity::VerificationService do
  let(:ec_key) { OpenSSL::PKey::EC.generate("prime256v1") }
  let(:private_key_pem) { ec_key.to_pem }
  let(:certificate_url) { "https://certs.example.test/leaf.pem" }
  let(:iat) { Time.now.to_i }
  let(:origid) { "550e8400-e29b-41d4-a716-446655440000" }

  let(:request) do
    RSIP::Message.parse(
      "INVITE sip:12125551213@example.com SIP/2.0\r\n" \
      "Via: SIP/2.0/UDP client.example.com;branch=z9hG4bK-test\r\n" \
      "From: <sip:12125551212@example.com>;tag=from-tag\r\n" \
      "To: <sip:12125551213@example.com>\r\n" \
      "Call-ID: verification-test@example.com\r\n" \
      "CSeq: 1 INVITE\r\n" \
      "Max-Forwards: 70\r\n" \
      "Content-Length: 0\r\n\r\n"
    )
  end

  let(:certificate_pem) { build_self_signed_cert(ec_key) }

  let(:trust_store) do
    store = OpenSSL::X509::Store.new
    store.add_cert(OpenSSL::X509::Certificate.new(certificate_pem))
    store
  end

  let(:revocation_status) do
    RSIP::Auth::Identity::RevocationStatus.new(
      status: :good,
      checked_at: iat - 1,
      next_update: iat + 3600,
      source: :caller
    )
  end

  let(:signed_request) do
    RSIP::Auth::Identity::AuthenticationService.sign(
      request,
      private_key_pem: private_key_pem,
      certificate_url: certificate_url,
      profile: :shaken,
      attest: "A",
      origid: origid,
      iat: iat
    )
  end

  def build_self_signed_cert(key, tn_str = "12125551212")
    cert = OpenSSL::X509::Certificate.new
    cert.version = 2
    cert.serial = 1
    cert.subject = OpenSSL::X509::Name.parse("/CN=TestLeaf")
    cert.issuer = cert.subject
    cert.public_key = key
    cert.not_before = Time.now - 3600
    cert.not_after = Time.now + 3600
    ef = OpenSSL::X509::ExtensionFactory.new
    ef.subject_certificate = cert
    ef.issuer_certificate = cert
    tnauthlist_der = OpenSSL::ASN1::Sequence([
      OpenSSL::ASN1::Sequence([
        OpenSSL::ASN1::IA5String(tn_str)
      ], 2, :CONTEXT_SPECIFIC)
    ])
    cert.add_extension(ef.create_ext("basicConstraints", "CA:FALSE"))
    cert.add_extension(ef.create_ext("keyUsage", "digitalSignature"))
    cert.add_extension(
      OpenSSL::X509::Extension.new("1.3.6.1.5.5.7.1.26", tnauthlist_der.to_der)
    )
    cert.sign(key, OpenSSL::Digest.new("SHA256"))
    cert.to_pem
  end

  def verify(request_to_verify, **options)
    described_class.verify(
      request_to_verify,
      certificate_chain_pem: certificate_pem,
      trust_store: trust_store,
      now: iat,
      revocation: revocation_status,
      **options
    )
  end

  describe ".verify" do
    it "verifies a request signed by AuthenticationService" do
      result = verify(signed_request)

      expect(result.valid).to eq(true)
      expect(result.code).to eq("verified")
      expect(result.profile).to eq("shaken")
    end

    it "returns missing_identity when the request has no Identity header" do
      result = verify(request)

      expect(result.valid).to eq(false)
      expect(result.code).to eq("missing_identity")
      expect(result.status_code).to eq(428)
    end

    it "returns orig_mismatch when the From identity is tampered with on the wire" do
      tampered = request_from_raw(
        signed_request.serialize.sub("12125551212", "12125551214")
      )

      result = verify(tampered)

      expect(result.valid).to eq(false)
      expect(result.code).to eq("orig_mismatch")
    end

    it "returns bad_identity_info when the certificate chain is missing" do
      result = described_class.verify(
        signed_request,
        trust_store: trust_store,
        now: iat,
        revocation: revocation_status
      )

      expect(result.valid).to eq(false)
      expect(result.code).to eq("bad_identity_info")
      expect(result.status_code).to eq(436)
    end

    it "returns bad_identity_info when the trust store is missing" do
      result = described_class.verify(
        signed_request,
        certificate_chain_pem: certificate_pem,
        now: iat,
        revocation: revocation_status
      )

      expect(result.valid).to eq(false)
      expect(result.code).to eq("bad_identity_info")
      expect(result.status_code).to eq(436)
    end

    it "returns iat_too_old for a stale PASSporT" do
      result = verify(signed_request, now: iat + 600, iat_leeway: 5)

      expect(result.valid).to eq(false)
      expect(result.code).to eq("iat_too_old")
    end

    it "returns revocation_unknown when no revocation status is supplied" do
      result = described_class.verify(
        signed_request,
        certificate_chain_pem: certificate_pem,
        trust_store: trust_store,
        now: iat
      )

      expect(result.valid).to eq(false)
      expect(result.code).to eq("revocation_unknown")
      expect(result.status_code).to eq(437)
    end

    it "returns invalid_identity_header when multiple Identity headers are present" do
      identity_value = signed_request.headers_by_key("identity").first.value
      raw = signed_request.serialize.sub(
        "\r\n\r\n",
        "\r\nIdentity: #{identity_value}\r\n\r\n"
      )
      request_with_duplicates = request_from_raw(raw)

      result = verify(request_with_duplicates)

      expect(result.valid).to eq(false)
      expect(result.code).to eq("invalid_identity_header")
      expect(result.status_code).to eq(438)
    end
  end

  def request_from_raw(raw)
    RSIP::Message.parse(raw)
  end
  describe "wire-level negative paths" do
    it "returns dest_mismatch when the To header is swapped on the wire" do
      tampered = signed_request.serialize.sub(
        "To: <sip:12125551213@example.com>",
        "To: <sip:19995550000@example.com>"
      )
      expect(tampered).not_to eq(signed_request.serialize)
      swapped = request_from_raw(tampered)

      result = verify(swapped)

      expect(result.valid).to eq(false)
      expect(result.code).to eq("dest_mismatch")
      expect(result.status_code).to eq(438)
    end

    it "returns invalid_identity_header for a structurally broken Identity header" do
      tampered = signed_request.serialize.sub(
        /Identity: .+\r\n/,
        "Identity: ~.~.~\r\n"
      )
      expect(tampered).not_to eq(signed_request.serialize)
      broken = request_from_raw(tampered)

      result = verify(broken)

      expect(result.valid).to eq(false)
      expect(result.code).to eq("invalid_identity_header")
      expect(result.status_code).to eq(438)
    end
  end
  describe "forged-token callback suppression" do
    it "does not invoke the SPC authorization callback for a forged token" do
      callback_calls = []
      forged = RSIP::Auth::Identity::AuthenticationService.sign(
        request,
        private_key_pem: OpenSSL::PKey::EC.generate("prime256v1").to_pem,
        certificate_url: certificate_url,
        profile: :shaken,
        attest: "A",
        origid: origid,
        iat: iat
      )

      result = verify(forged, authorization: lambda { |_kind, _value, _tn|
        callback_calls << true
        true
      })

      expect(result.valid).to eq(false)
      expect(result.code).to eq("signature_failed")
      expect(callback_calls).to be_empty
    end
  end
end
