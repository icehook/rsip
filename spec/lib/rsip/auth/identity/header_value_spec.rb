require "spec_helper"

RSpec.describe RSIP::Auth::Identity::HeaderValue do
  let(:token) { "eyJhbGciOiJFUzI1NiJ9.eyJpYXQiOjF9.signature" }
  let(:info) { "https://certs.example.test/leaf.pem" }

  describe ".parse" do
    it "parses a valid Identity header with required and profile parameters" do
      parsed = described_class.parse(
        "#{token};info=<#{info}>;alg=ES256;ppt=shaken"
      )

      expect(parsed["valid"]).to eq(true)
      expect(parsed["token"]).to eq(token)
      expect(parsed["params"]).to include(
        "info" => info,
        "alg" => "ES256",
        "ppt" => "shaken"
      )
      expect(parsed["errors"]).to eq([])
    end

    it "rejects a missing token" do
      parsed = described_class.parse(";info=<#{info}>;alg=ES256")

      expect(parsed["valid"]).to eq(false)
      expect(parsed["errors"]).to include("Identity token is missing")
    end

    it "rejects a missing info parameter" do
      parsed = described_class.parse("#{token};alg=ES256")

      expect(parsed["valid"]).to eq(false)
      expect(parsed["errors"]).to include("Identity header requires an info parameter")
    end

    it "rejects a non-HTTPS info URL" do
      parsed = described_class.parse("#{token};info=http://certs.example.test/leaf.pem;alg=ES256")

      expect(parsed["valid"]).to eq(false)
      expect(parsed["errors"]).to include("Identity info parameter must be an HTTPS URL")
    end

    it "rejects an unsupported algorithm" do
      parsed = described_class.parse("#{token};info=<#{info}>;alg=RS256")

      expect(parsed["valid"]).to eq(false)
      expect(parsed["errors"]).to include("Unsupported Identity alg: RS256")
    end

    it "rejects CR and LF characters" do
      ["\r", "\n"].each do |line_break|
        parsed = described_class.parse("#{token};info=<#{info}>#{line_break};alg=ES256")

        expect(parsed["valid"]).to eq(false)
        expect(parsed["errors"]).to include("Identity header must not contain CR or LF characters")
      end
    end

    it "rejects a token that is not a compact JWS" do
      parsed = described_class.parse("not-a-jws;info=<#{info}>;alg=ES256")

      expect(parsed["valid"]).to eq(false)
      expect(parsed["errors"]).to include(
        "Identity token must be a compact JWS with three non-empty parts"
      )
    end

    it "preserves unknown extension parameters" do
      parsed = described_class.parse(
        "#{token};info=<#{info}>;alg=ES256;foo=bar;vendor-param=hello"
      )

      expect(parsed["valid"]).to eq(true)
      expect(parsed["params"]).to include("foo" => "bar", "vendor-param" => "hello")
    end

    it "normalizes angle-bracketed info URLs" do
      parsed = described_class.parse("#{token};info=<#{info}>;alg=ES256")

      expect(parsed["valid"]).to eq(true)
      expect(parsed["params"]["info"]).to eq(info)
    end

    it "rejects duplicate identity parameters" do
      ["info=<#{info}>;info=<#{info}>", "alg=ES256;alg=ES256", "ppt=shaken;ppt=shaken"].each do |duplicates|
        parsed = described_class.parse("#{token};#{duplicates}")

        expect(parsed["valid"]).to eq(false)
      end
    end

    it "counts duplicate parameter keys case-insensitively with whitespace around equals" do
      parsed = described_class.parse(
        "#{token}; info = <#{info}>; INFO\t= <#{info}>; alg = ES256; ALG = ES256; ppt = shaken; PpT = shaken"
      )

      expect(parsed["valid"]).to eq(false)
      expect(parsed["errors"]).to include(
        "Duplicate info parameter", "Duplicate alg parameter", "Duplicate ppt parameter"
      )
      expect(parsed["params"]).not_to include("info", "alg", "ppt")
    end

    it "keeps parameter-like text inside bracketed and escaped quoted values" do
      cert_url = "#{info};alg=not-a-parameter?info=also-not-a-parameter"
      note = 'quoted\" text;alg=also-just-text;info=<unclosed'
      parsed = described_class.parse(
        "#{token};info=<#{cert_url}>;note=\"#{note}\";alg=ES256;ppt=shaken"
      )

      expect(parsed["valid"]).to eq(true)
      expect(parsed["params"]).to include("info" => cert_url, "note" => note, "alg" => "ES256", "ppt" => "shaken")
    end

    it "rejects duplicates even when required parameters are otherwise present" do
      parsed = described_class.parse(
        "#{token};alg=ES256;info=<#{info}>;info=<#{info}>"
      )

      expect(parsed["valid"]).to eq(false)
      expect(parsed["errors"]).to include("Duplicate info parameter")
    end
  end

  describe ".build" do
    it "builds a valid Identity header" do
      header = described_class.build(
        token: token,
        info: info,
        alg: "ES256",
        ppt: "shaken",
        extra_params: { "foo" => "bar" }
      )

      expect(header).to eq("#{token};info=<#{info}>;alg=ES256;ppt=shaken;foo=bar")
    end

    it "round-trips the structured value through build and parse" do
      header = described_class.build(token: token, info: info, ppt: "shaken")
      parsed = described_class.parse(header)

      expect(parsed).to include("token" => token, "valid" => true, "errors" => [])
      expect(parsed["params"]).to eq("info" => info, "alg" => "ES256", "ppt" => "shaken")
    end

    it "rejects unsupported algorithms" do
      expect do
        described_class.build(token: token, info: info, alg: "RS256")
      end.to raise_error(ArgumentError, "Unsupported algorithm: RS256")
    end
  end
end
