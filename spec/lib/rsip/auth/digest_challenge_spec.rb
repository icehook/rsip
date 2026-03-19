# frozen_string_literal: true

require "spec_helper"

RSpec.describe RSIP::Auth::DigestChallenge do
  let(:realm) { "sip.example.com" }

  # ---------------------------------------------------------------------------
  # .generate
  # ---------------------------------------------------------------------------
  describe ".generate" do
    subject(:params) { described_class.generate(realm: realm) }

    it "returns a hash with realm, nonce, algorithm, and qop keys" do
      expect(params).to include("realm", "nonce", "algorithm", "qop")
    end

    it "sets realm to the supplied value" do
      expect(params["realm"]).to eq(realm)
    end

    it "defaults algorithm to MD5" do
      expect(params["algorithm"]).to eq("MD5")
    end

    it "defaults qop to auth" do
      expect(params["qop"]).to eq("auth")
    end

    it "returns a non-empty nonce string" do
      expect(params["nonce"]).to be_a(String)
      expect(params["nonce"]).not_to be_empty
    end

    it "nonce has three colon-separated parts" do
      expect(params["nonce"].split(":").length).to eq(3)
    end

    it "accepts a custom algorithm" do
      p = described_class.generate(realm: realm, algorithm: "MD5-sess")
      expect(p["algorithm"]).to eq("MD5-sess")
    end

    context "when qop is nil" do
      subject(:params) { described_class.generate(realm: realm, qop: nil) }

      it "omits the qop key from the returned hash" do
        expect(params).not_to have_key("qop")
      end
    end
  end

  # ---------------------------------------------------------------------------
  # .build_header
  # ---------------------------------------------------------------------------
  describe ".build_header" do
    let(:params) { described_class.generate(realm: realm) }
    subject(:header) { described_class.build_header(params) }

    it "returns a string starting with 'Digest '" do
      expect(header).to start_with("Digest ")
    end

    it "double-quotes the realm value" do
      expect(header).to include("realm=\"#{realm}\"")
    end

    it "double-quotes the nonce value" do
      expect(header).to include("nonce=\"#{params["nonce"]}\"")
    end

    it "double-quotes the qop value" do
      expect(header).to include('qop="auth"')
    end

    it "does NOT quote the algorithm value" do
      expect(header).to include("algorithm=MD5")
      expect(header).not_to include('algorithm="MD5"')
    end

    context "when qop is not present in params" do
      let(:params) { described_class.generate(realm: realm, qop: nil) }

      it "omits the qop pair entirely" do
        expect(header).not_to include("qop")
      end
    end
  end

  # ---------------------------------------------------------------------------
  # .valid_nonce?
  # ---------------------------------------------------------------------------
  describe ".valid_nonce?" do
    context "with a freshly generated nonce" do
      it "returns :valid" do
        nonce = described_class.generate(realm: realm)["nonce"]
        expect(described_class.valid_nonce?(nonce)).to eq(:valid)
      end
    end

    context "with a tampered nonce (wrong HMAC)" do
      it "returns :invalid" do
        nonce = described_class.generate(realm: realm)["nonce"]
        parts = nonce.split(":")
        parts[2] = "0" * parts[2].length  # zero out the HMAC
        tampered = parts.join(":")
        expect(described_class.valid_nonce?(tampered)).to eq(:invalid)
      end
    end

    context "with a nonce that cannot be parsed" do
      it "returns :invalid for a random string" do
        expect(described_class.valid_nonce?("not-a-real-nonce")).to eq(:invalid)
      end

      it "returns :invalid for an empty string" do
        expect(described_class.valid_nonce?("")).to eq(:invalid)
      end
    end

    context "with an expired nonce" do
      it "returns :stale" do
        # Build a nonce with a timestamp 600 seconds in the past
        old_timestamp = Time.now.to_i - 600
        random = "aabbccdd11223344"

        secret = described_class.const_get(:NONCE_SECRET)
        hmac   = OpenSSL::HMAC.hexdigest("SHA256", secret, "#{old_timestamp}:#{random}")
        nonce  = "#{old_timestamp.to_s(16)}:#{random}:#{hmac}"

        expect(described_class.valid_nonce?(nonce, max_age_seconds: 300)).to eq(:stale)
      end
    end
  end

  # ---------------------------------------------------------------------------
  # .stale_challenge
  # ---------------------------------------------------------------------------
  describe ".stale_challenge" do
    subject(:params) { described_class.stale_challenge(realm: realm) }

    it "includes stale => true" do
      expect(params["stale"]).to eq("true")
    end

    it "still includes realm, nonce, algorithm, and qop" do
      expect(params).to include("realm", "nonce", "algorithm", "qop")
    end

    it "sets realm correctly" do
      expect(params["realm"]).to eq(realm)
    end
  end
end
