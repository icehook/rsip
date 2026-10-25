require "spec_helper"
require "base64"

RSpec.describe RSIP::Auth::ShakenStir do
  let(:ec_key) { OpenSSL::PKey::EC.generate("prime256v1") }
  let(:private_key_pem) { ec_key.to_pem }
  let(:public_key_pem) { ec_key.to_pem }
  let(:x5u) { "https://certs.example.com/spc.pem" }
  let(:origid) { "550e8400-e29b-41d4-a716-446655440000" }
  let(:iat) { 1_700_000_000 }

  def build_self_signed_cert_pem(key)
    cert = OpenSSL::X509::Certificate.new
    cert.version = 2
    cert.serial = 1
    cert.subject = OpenSSL::X509::Name.parse("/CN=rsip-shaken")
    cert.issuer = cert.subject
    cert.public_key = OpenSSL::PKey.read(key.to_pem)
    cert.not_before = Time.now - 60
    cert.not_after = Time.now + 3600
    cert.sign(key, OpenSSL::Digest.new("SHA256"))
    cert.to_pem
  end

  describe ".sign_passport and .verify_passport" do
    it "signs and verifies a SHAKEN PASSporT with a public key" do
      passport = described_class.sign_passport(
        orig: "12125551212",
        dest: "12125551213",
        attest: "A",
        origid: origid,
        x5u: x5u,
        private_key_pem: private_key_pem,
        iat: iat
      )

      result = described_class.verify_passport(
        passport: passport,
        public_key_pem: public_key_pem,
        expected_x5u: x5u,
        now: iat,
        iat_leeway: 5
      )

      expect(result["valid"]).to eq(true)
      expect(result["payload"]["attest"]).to eq("A")
      expect(result["payload"]["origid"]).to eq(origid)
      expect(result["payload"]["orig"]).to eq({ "tn" => "12125551212" })
      expect(result["payload"]["dest"]).to eq({ "tn" => ["12125551213"] })
      expect(result["header"]["ppt"]).to eq("shaken")
      expect(result["header"]["alg"]).to eq("ES256")
    end

    it "verifies with certificate input (RFC 8226 certificate path)" do
      current_iat = Time.now.to_i
      certificate_pem = build_self_signed_cert_pem(ec_key)
      passport = described_class.sign_passport(
        orig: "12125551212",
        dest: ["12125551213"],
        attest: "B",
        origid: origid,
        x5u: x5u,
        private_key_pem: private_key_pem,
        iat: current_iat
      )

      result = described_class.verify_passport(
        passport: passport,
        certificate_pem: certificate_pem,
        now: current_iat,
        iat_leeway: 5
      )

      expect(result["valid"]).to eq(true)
      expect(result["errors"]).to eq([])
    end

    it "fails verification when the token is tampered" do
      passport = described_class.sign_passport(
        orig: "12125551212",
        dest: "12125551213",
        attest: "C",
        origid: origid,
        x5u: x5u,
        private_key_pem: private_key_pem,
        iat: iat
      )

      parts = passport.split(".")
      payload = MultiJson.load(Base64.urlsafe_decode64(parts[1] + ("=" * ((4 - parts[1].length % 4) % 4))))
      payload["attest"] = "A"
      tampered_payload = Base64.urlsafe_encode64(MultiJson.dump(payload)).delete("=")
      tampered = [parts[0], tampered_payload, parts[2]].join(".")

      result = described_class.verify_passport(
        passport: tampered,
        public_key_pem: public_key_pem,
        now: iat,
        iat_leeway: 5
      )

      expect(result["valid"]).to eq(false)
      expect(result["errors"]).to include("PASSporT signature verification failed")
    end

    it "fails closed when no key or certificate is supplied" do
      passport = described_class.sign_passport(
        orig: "12125551212",
        dest: "12125551213",
        attest: "A",
        origid: origid,
        x5u: x5u,
        private_key_pem: private_key_pem,
        iat: iat
      )

      result = described_class.verify_passport(
        passport: passport,
        now: iat,
        iat_leeway: 5
      )

      expect(result["valid"]).to eq(false)
      expect(result["errors"]).to include(/public_key_pem or certificate_pem/)
    end
  end

  describe ".build_identity_header and .parse_identity_header" do
    it "builds and parses an Identity header value" do
      passport = described_class.sign_passport(
        orig: "12125551212",
        dest: "12125551213",
        attest: "A",
        origid: origid,
        x5u: x5u,
        private_key_pem: private_key_pem,
        iat: iat
      )

      header = described_class.build_identity_header(
        passport: passport,
        info: x5u
      )
      parsed = described_class.parse_identity_header(header)

      expect(parsed["passport"]).to eq(passport)
      expect(parsed["params"]["info"]).to eq(x5u)
      expect(parsed["params"]["alg"]).to eq("ES256")
      expect(parsed["params"]["ppt"]).to eq("shaken")
    end
  end

  describe ".sign_passport validation" do
    it "raises for invalid SHAKEN attestation" do
      expect do
        described_class.sign_passport(
          orig: "12125551212",
          dest: "12125551213",
          attest: "D",
          origid: origid,
          x5u: x5u,
          private_key_pem: private_key_pem
        )
      end.to raise_error(ArgumentError, /attestation/i)
    end
  end
end
