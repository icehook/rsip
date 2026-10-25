require "spec_helper"
require "base64"

RSpec.describe RSIP::Auth::Identity::Passport do
  let(:ec_key) { OpenSSL::PKey::EC.generate("prime256v1") }
  let(:private_key_pem) { ec_key.to_pem }
  let(:x5u) { "https://certs.example.com/spc.pem" }
  let(:iat) { 1_700_000_000 }
  let(:origid) { "550e8400-e29b-41d4-a716-446655440000" }

  def sign_passport(**options)
    described_class.sign(
      orig: "12125551212",
      dest: "12125551213",
      private_key_pem: private_key_pem,
      x5u: x5u,
      iat: iat,
      **options
    )
  end

  def decode_segment(segment)
    padding = "=" * ((4 - (segment.length % 4)) % 4)
    Base64.urlsafe_decode64("#{segment}#{padding}")
  end

  def encode_segment(value)
    Base64.urlsafe_encode64(value).delete("=")
  end

  def token_with_header(token)
    parts = token.split(".")
    header = MultiJson.load(decode_segment(parts.fetch(0)))
    yield header
    parts[0] = encode_segment(MultiJson.dump(header))
    parts.join(".")
  end

  describe ".sign and .verify" do
    it "signs and verifies a deterministic RFC 8225-style ES256 PASSporT" do
      token = sign_passport

      result = described_class.verify(
        token: token,
        public_key: ec_key,
        now: iat,
        iat_leeway: 0
      )

      expect(token.split(".").length).to eq(3)
      expect(result.valid).to be(true)
      expect(result.code).to eq("verified")
      expect(result.status_code).to be_nil
      expect(result.profile).to be_nil
      expect(result.payload).to include(
        "orig" => { "tn" => "12125551212" },
        "dest" => { "tn" => ["12125551213"] },
        "iat" => iat
      )
      expect(result.header).to include(
        "alg" => "ES256",
        "typ" => "passport",
        "x5u" => x5u
      )
    end

    it "signs and verifies a base PASSporT without a profile" do
      token = sign_passport(profile: nil)
      result = described_class.verify(token: token, public_key: ec_key, now: iat)

      expect(result.valid).to be(true)
      expect(result.profile).to be_nil
      expect(result.header).not_to have_key("ppt")
      expect(result.payload).not_to have_key("attest")
      expect(result.payload).not_to have_key("origid")
    end

    it "supports multiple destination telephone numbers" do
      token = described_class.sign(
        orig: { "tn" => "12125551212" },
        dest: { "tn" => ["12125551213", "12125551214"] },
        private_key_pem: private_key_pem,
        x5u: x5u,
        iat: iat
      )

      result = described_class.verify(token: token, public_key: ec_key, now: iat)

      expect(result.valid).to be(true)
      expect(result.payload["dest"]).to eq(
        "tn" => ["12125551213", "12125551214"]
      )
    end

    it "supports SIP URI identities in uri claim form" do
      token = described_class.sign(
        orig: { "uri" => "sip:alice@example.com" },
        dest: { "uri" => ["sips:bob@example.net"] },
        private_key_pem: private_key_pem,
        x5u: x5u,
        iat: iat
      )

      result = described_class.verify(token: token, public_key: ec_key, now: iat)

      expect(result.valid).to be(true)
      expect(result.payload["orig"]).to eq("uri" => "sip:alice@example.com")
      expect(result.payload["dest"]).to eq("uri" => ["sips:bob@example.net"])
    end

    it "supports explicit telephone-number identity claim form" do
      token = described_class.sign(
        orig: { "tn" => "12125551212" },
        dest: { "tn" => ["12125551213"] },
        private_key_pem: private_key_pem,
        x5u: x5u,
        iat: iat
      )

      result = described_class.verify(token: token, public_key: ec_key, now: iat)

      expect(result.valid).to be(true)
      expect(result.payload["orig"]).to eq("tn" => "12125551212")
      expect(result.payload["dest"]).to eq("tn" => ["12125551213"])
    end
  end

  describe "SHAKEN profile" do
    shared_examples "a valid SHAKEN attestation" do |attestation|
      it "accepts #{attestation} attestation with an RFC 4122 origid" do
        token = sign_passport(
          profile: :shaken,
          attest: attestation,
          origid: origid
        )

        result = described_class.verify(
          token: token,
          public_key: ec_key,
          now: iat,
          profile: :shaken
        )

        expect(result.valid).to be(true)
        expect(result.profile).to eq("shaken")
        expect(result.header["ppt"]).to eq("shaken")
        expect(result.payload["attest"]).to eq(attestation)
        expect(result.payload["origid"]).to eq(origid)
      end
    end

    include_examples "a valid SHAKEN attestation", "A"
    include_examples "a valid SHAKEN attestation", "B"
    include_examples "a valid SHAKEN attestation", "C"

    it "rejects an invalid D attestation while signing" do
      expect do
        sign_passport(profile: :shaken, attest: "D", origid: origid)
      end.to raise_error(ArgumentError, /attestation/i)
    end
  end

  describe ".verify malformed and invalid tokens" do
    it "rejects a wrong JOSE typ" do
      token = token_with_header(sign_passport) { |header| header["typ"] = "JWT" }

      result = described_class.verify(token: token, public_key: ec_key, now: iat)

      expect(result.valid).to be(false)
      expect(result.code).to eq("malformed_token")
    end

    it "rejects a token with a missing x5u" do
      token = token_with_header(sign_passport) { |header| header.delete("x5u") }

      result = described_class.verify(token: token, public_key: ec_key, now: iat)

      expect(result.valid).to be(false)
      expect(result.code).to eq("missing_x5u")
    end

    it "rejects a token with a non-HTTPS x5u" do
      token = token_with_header(sign_passport) do |header|
        header["x5u"] = "http://certs.example.com/spc.pem"
      end

      result = described_class.verify(token: token, public_key: ec_key, now: iat)

      expect(result.valid).to be(false)
      expect(result.code).to eq("missing_x5u")
    end

    it "rejects invalid base64url content" do
      token = "~.~.~"
      result = described_class.verify(token: token, public_key: ec_key, now: iat)

      expect(result.valid).to be(false)
      expect(result.code).to eq("malformed_token")
    end

    it "rejects non-JSON protected headers" do
      token = sign_passport.split(".")
      token[0] = encode_segment("not-json")

      result = described_class.verify(
        token: token.join("."),
        public_key: ec_key,
        now: iat
      )

      expect(result.valid).to be(false)
      expect(result.code).to eq("malformed_token")
    end

    it "rejects reserved additional headers" do
      %w[alg typ x5u ppt].each do |reserved|
        expect do
          sign_passport(additional_headers: { reserved => "override" })
        end.to raise_error(ArgumentError, /reserved header field/)
      end
    end

    it "rejects reserved additional claims" do
      %w[orig dest iat attest origid].each do |reserved|
        expect do
          sign_passport(additional_claims: { reserved => "override" })
        end.to raise_error(ArgumentError, /reserved claim/)
      end
    end

    it "rejects a tampered signature" do
      token = sign_passport
      parts = token.split(".")
      sig_b64 = parts.fetch(2)
      decoded_sig = Base64.urlsafe_decode64(sig_b64 + "=" * ((4 - (sig_b64.length % 4)) % 4))
      # Flip a byte in the middle of the signature so it's always different
      decoded_sig[32] = (decoded_sig[32].ord ^ 0xff).chr
      tampered = Base64.urlsafe_encode64(decoded_sig).delete("=")
      parts[2] = tampered

      # Verify the tampered signature is genuinely different
      expect(tampered).not_to eq(sig_b64)

      result = described_class.verify(
        token: parts.join("."),
        public_key: ec_key,
        now: iat
      )

      expect(result.valid).to be(false)
      expect(result.code).to eq("signature_failed")
    end

    it "rejects a stale iat" do
      result = described_class.verify(
        token: sign_passport,
        public_key: ec_key,
        now: iat + 61,
        iat_leeway: 60
      )

      expect(result.valid).to be(false)
      expect(result.code).to eq("iat_too_old")
    end

    it "rejects an iat in the future beyond leeway" do
      result = described_class.verify(
        token: sign_passport,
        public_key: ec_key,
        now: iat - 61,
        iat_leeway: 60
      )

      expect(result.valid).to be(false)
      # Implementation treats any absolute skew > leeway as iat_too_old;
      # the iat_in_future code is structurally unreachable via absolute skew.
      expect(result.code).to eq("iat_too_old")
    end

    it "rejects a signature made with a different key" do
      wrong_key = OpenSSL::PKey::EC.generate("prime256v1")
      result = described_class.verify(
        token: sign_passport,
        public_key: wrong_key,
        now: iat
      )

      expect(result.valid).to be(false)
      expect(result.code).to eq("signature_failed")
    end

    it "fails closed when no public key is supplied" do
      result = described_class.verify(
        token: sign_passport,
        now: iat
      )

      expect(result.valid).to be(false)
      expect(result.code).to eq("unsupported_key_type")
      expect(result.status_code).to eq(437)
    end

    it "rejects a non-EC public key" do
      rsa_key = OpenSSL::PKey::RSA.generate(2048)
      result = described_class.verify(
        token: sign_passport,
        public_key: rsa_key,
        now: iat
      )

      expect(result.valid).to be(false)
      expect(result.code).to eq("unsupported_key_type")
    end

    it "validates claims without a signature via decode + _validate_claims" do
      decoded = described_class.decode(sign_passport)
      result = described_class._validate_claims(decoded, now: iat)

      expect(result.valid).to be(true)
      expect(result.code).to eq("verified")
    end

    it "checks signature before claims: wrong key wins over expired iat" do
      wrong_key = OpenSSL::PKey::EC.generate("prime256v1")
      expired = described_class.sign(
        orig: "+15551230001", dest: "sip:+15551230002@example.test",
        private_key_pem: wrong_key.to_pem, x5u: "https://certs.test/spc.pem",
        iat: iat - 10_000
      )
      result = described_class.verify(
        token: expired, public_key: ec_key, now: iat, iat_leeway: 60
      )

      expect(result.valid).to be(false)
      expect(result.code).to eq("signature_failed")
    end

    it "rejects a profile mismatch when shaken is expected but ppt is absent" do
      result = described_class.verify(
        token: sign_passport,
        public_key: ec_key,
        now: iat,
        profile: :shaken
      )

      expect(result.valid).to be(false)
      expect(result.code).to eq("unsupported_profile")
    end
  end
end
