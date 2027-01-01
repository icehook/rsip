# frozen_string_literal: true

require "spec_helper"

RSpec.describe RSIP::Auth::DigestResponse do
  # Shared challenge fixtures
  let(:realm)    { "sip.example.com" }
  let(:nonce)    { "abc123nonce" }
  let(:username) { "alice" }
  let(:password) { "secret" }
  let(:method)   { "REGISTER" }
  let(:uri)      { "sip:sip.example.com" }

  let(:base_challenge) do
    { "realm" => realm, "nonce" => nonce }
  end

  # ---------------------------------------------------------------------------
  # .compute — no qop (legacy mode)
  # ---------------------------------------------------------------------------
  describe ".compute — no qop" do
    subject(:params) do
      described_class.compute(
        challenge: base_challenge,
        username:  username,
        password:  password,
        method:    method,
        uri:       uri
      )
    end

    it "returns required keys" do
      expect(params).to include("username", "realm", "nonce", "uri", "algorithm", "response")
    end

    it "does not include nc or cnonce" do
      expect(params).not_to include("nc", "cnonce")
    end

    it "does not include qop" do
      expect(params).not_to have_key("qop")
    end

    it "computes response as MD5(HA1:nonce:HA2)" do
      ha1      = Digest::MD5.hexdigest("#{username}:#{realm}:#{password}")
      ha2      = Digest::MD5.hexdigest("#{method}:#{uri}")
      expected = Digest::MD5.hexdigest("#{ha1}:#{nonce}:#{ha2}")
      expect(params["response"]).to eq(expected)
    end

    it "sets algorithm to MD5 by default" do
      expect(params["algorithm"]).to eq("MD5")
    end
  end

  # ---------------------------------------------------------------------------
  # .compute — qop=auth
  # ---------------------------------------------------------------------------
  describe ".compute — qop=auth" do
    let(:challenge) { base_challenge.merge("qop" => "auth") }
    let(:cnonce)    { "deadbeef01234567" }
    let(:nc)        { "00000001" }

    subject(:params) do
      described_class.compute(
        challenge: challenge,
        username:  username,
        password:  password,
        method:    method,
        uri:       uri,
        cnonce:    cnonce,
        nc:        nc
      )
    end

    it "includes nc, cnonce, and qop" do
      expect(params).to include("nc", "cnonce", "qop")
    end

    it "sets nc to the provided value" do
      expect(params["nc"]).to eq(nc)
    end

    it "sets cnonce to the provided value" do
      expect(params["cnonce"]).to eq(cnonce)
    end

    it "sets qop to auth" do
      expect(params["qop"]).to eq("auth")
    end

    it "computes response as MD5(HA1:nonce:nc:cnonce:qop:HA2)" do
      ha1      = Digest::MD5.hexdigest("#{username}:#{realm}:#{password}")
      ha2      = Digest::MD5.hexdigest("#{method}:#{uri}")
      expected = Digest::MD5.hexdigest("#{ha1}:#{nonce}:#{nc}:#{cnonce}:auth:#{ha2}")
      expect(params["response"]).to eq(expected)
    end
  end

  # ---------------------------------------------------------------------------
  # .compute — qop=auth-int
  # ---------------------------------------------------------------------------
  describe ".compute — qop=auth-int" do
    let(:body)      { "v=0\r\no=alice 2890844526 2890844526 IN IP4 pc33.atlanta.com\r\n" }
    let(:challenge) { base_challenge.merge("qop" => "auth-int") }
    let(:cnonce)    { "cafebabe01234567" }
    let(:nc)        { "00000001" }

    subject(:params) do
      described_class.compute(
        challenge: challenge,
        username:  username,
        password:  password,
        method:    "INVITE",
        uri:       uri,
        body:      body,
        cnonce:    cnonce,
        nc:        nc
      )
    end

    it "includes nc, cnonce, and qop" do
      expect(params).to include("nc", "cnonce", "qop")
    end

    it "sets qop to auth-int" do
      expect(params["qop"]).to eq("auth-int")
    end

    it "incorporates the body hash in HA2" do
      ha1        = Digest::MD5.hexdigest("#{username}:#{realm}:#{password}")
      body_hash  = Digest::MD5.hexdigest(body)
      ha2        = Digest::MD5.hexdigest("INVITE:#{uri}:#{body_hash}")
      expected   = Digest::MD5.hexdigest("#{ha1}:#{nonce}:#{nc}:#{cnonce}:auth-int:#{ha2}")
      expect(params["response"]).to eq(expected)
    end

    it "treats a nil body as empty string" do
      params_nil_body = described_class.compute(
        challenge: challenge,
        username:  username,
        password:  password,
        method:    "INVITE",
        uri:       uri,
        body:      nil,
        cnonce:    cnonce,
        nc:        nc
      )
      ha1       = Digest::MD5.hexdigest("#{username}:#{realm}:#{password}")
      body_hash = Digest::MD5.hexdigest("")
      ha2       = Digest::MD5.hexdigest("INVITE:#{uri}:#{body_hash}")
      expected  = Digest::MD5.hexdigest("#{ha1}:#{nonce}:#{nc}:#{cnonce}:auth-int:#{ha2}")
      expect(params_nil_body["response"]).to eq(expected)
    end
  end

  # ---------------------------------------------------------------------------
  # .compute — algorithm=MD5-sess
  # ---------------------------------------------------------------------------
  describe ".compute with multiple offered qop values" do
    def compute_with_qop(offer)
      described_class.compute(
        challenge: base_challenge.merge("qop" => offer),
        username: username,
        password: password,
        method: method,
        uri: uri,
        body: "request body",
        cnonce: "deadbeef01234567"
      )
    end

    it "selects auth instead of auth-int regardless of offer order" do
      params = compute_with_qop("auth-int, extension, AUTH")

      expect(params).to eq(compute_with_qop("auth"))
      expect(described_class.build_header(params)).to include(", qop=auth,")
    end

    it "selects auth-int when no auth token is offered" do
      params = compute_with_qop("extension, auth-int")

      expect(params).to eq(compute_with_qop("auth-int"))
      expect(described_class.build_header(params)).to include(", qop=auth-int,")
    end

    it "rejects unsupported and empty explicit offers" do
      ["auth-extension, other", ""].each do |offer|
        expect { compute_with_qop(offer) }.to raise_error(ArgumentError, /Unsupported digest qop/)
      end
    end

    it "answers a quoted list with the single selected token" do
      params = compute_with_qop("\"auth,auth-int\"")

      expect(params).to eq(compute_with_qop("auth"))
      expect(params["qop"]).to eq("auth")
    end
  end

  describe ".compute — algorithm=MD5-sess" do
    let(:challenge) do
      base_challenge.merge("algorithm" => "MD5-sess", "qop" => "auth")
    end
    let(:cnonce) { "1234abcd5678ef90" }
    let(:nc)     { "00000001" }

    subject(:params) do
      described_class.compute(
        challenge: challenge,
        username:  username,
        password:  password,
        method:    method,
        uri:       uri,
        cnonce:    cnonce,
        nc:        nc
      )
    end

    it "uses extended HA1 = MD5(MD5(u:r:p):nonce:cnonce)" do
      base_ha1 = Digest::MD5.hexdigest("#{username}:#{realm}:#{password}")
      ha1      = Digest::MD5.hexdigest("#{base_ha1}:#{nonce}:#{cnonce}")
      ha2      = Digest::MD5.hexdigest("#{method}:#{uri}")
      expected = Digest::MD5.hexdigest("#{ha1}:#{nonce}:#{nc}:#{cnonce}:auth:#{ha2}")
      expect(params["response"]).to eq(expected)
    end

    it "sets algorithm to MD5-sess" do
      expect(params["algorithm"]).to eq("MD5-sess")
    end
  end

  # ---------------------------------------------------------------------------
  # .compute — RFC 7616 Section 3.9.1 test vector
  # ---------------------------------------------------------------------------
  describe ".compute — RFC 7616 §3.9.1 test vector" do
    # Values taken verbatim from RFC 7616 §3.9.1
    let(:tv_challenge) do
      {
        "realm"     => "http-auth@example.org",
        "nonce"     => "7ypf/xlj9XXwfDPEoM4URrv/xwf94BcCAzFZH4GiTo0v",
        "algorithm" => "MD5",
        "qop"       => "auth",
      }
    end

    subject(:params) do
      described_class.compute(
        challenge: tv_challenge,
        username:  "Mufasa",
        password:  "Circle of Life",
        method:    "GET",
        uri:       "/dir/index.html",
        cnonce:    "f2/wE4q74E6zIJEtWaHKaf5wv/H5QzzpXusqGemxURZJ",
        nc:        "00000001"
      )
    end

    it "produces the expected response digest" do
      expect(params["response"]).to eq("8ca523f5e9506fed4657c9700eebdbec")
    end
  end

  # ---------------------------------------------------------------------------
  # .compute — opaque passthrough
  # ---------------------------------------------------------------------------
  describe ".compute — opaque passthrough" do
    let(:challenge) { base_challenge.merge("opaque" => "FQhe/qaU925kfnzjCev0ciny7QMkPqMAFRtzCUYo5tdS") }

    subject(:params) do
      described_class.compute(
        challenge: challenge,
        username:  username,
        password:  password,
        method:    method,
        uri:       uri
      )
    end

    it "includes opaque from the challenge" do
      expect(params["opaque"]).to eq("FQhe/qaU925kfnzjCev0ciny7QMkPqMAFRtzCUYo5tdS")
    end
  end

  describe ".compute — no opaque in challenge" do
    subject(:params) do
      described_class.compute(
        challenge: base_challenge,
        username:  username,
        password:  password,
        method:    method,
        uri:       uri
      )
    end

    it "does not include opaque key" do
      expect(params).not_to have_key("opaque")
    end
  end

  # ---------------------------------------------------------------------------
  # .build_header
  # ---------------------------------------------------------------------------
  describe ".build_header" do
    let(:full_params) do
      {
        "username"  => "alice",
        "realm"     => "sip.example.com",
        "nonce"     => "abc123",
        "uri"       => "sip:sip.example.com",
        "algorithm" => "MD5",
        "qop"       => "auth",
        "nc"        => "00000001",
        "cnonce"    => "deadbeef",
        "response"  => "6629fae49393a05397450978507c4ef1",
      }
    end

    subject(:header) { described_class.build_header(full_params) }

    it "returns a string starting with 'Digest '" do
      expect(header).to start_with("Digest ")
    end

    it "double-quotes username" do
      expect(header).to include('username="alice"')
    end

    it "double-quotes realm" do
      expect(header).to include('realm="sip.example.com"')
    end

    it "double-quotes nonce" do
      expect(header).to include('nonce="abc123"')
    end

    it "double-quotes uri" do
      expect(header).to include('uri="sip:sip.example.com"')
    end

    it "double-quotes response" do
      expect(header).to include('response="6629fae49393a05397450978507c4ef1"')
    end

    it "does not quote algorithm" do
      expect(header).to include("algorithm=MD5")
      expect(header).not_to include('algorithm="MD5"')
    end

    it "does not quote qop" do
      expect(header).to include("qop=auth")
      expect(header).not_to include('qop="auth"')
    end

    it "does not quote nc" do
      expect(header).to include("nc=00000001")
      expect(header).not_to include('nc="00000001"')
    end

    context "when params have no qop, nc, or cnonce" do
      let(:minimal_params) do
        {
          "username"  => "alice",
          "realm"     => "sip.example.com",
          "nonce"     => "abc123",
          "uri"       => "sip:sip.example.com",
          "algorithm" => "MD5",
          "response"  => "deadbeef",
        }
      end

      subject(:minimal_header) { described_class.build_header(minimal_params) }

      it "omits qop" do
        expect(minimal_header).not_to include("qop")
      end

      it "omits nc" do
        expect(minimal_header).not_to include("nc=")
      end

      it "omits cnonce" do
        expect(minimal_header).not_to include("cnonce")
      end
    end

    context "when proxy: true" do
      it "returns the same Digest value string (header name is caller's responsibility)" do
        proxy_header = described_class.build_header(full_params, proxy: true)
        expect(proxy_header).to start_with("Digest ")
      end
    end
  end

  # ---------------------------------------------------------------------------
  # Round-trip: compute → build_header produces a parseable value
  # ---------------------------------------------------------------------------
  describe "round-trip" do
    let(:challenge) { base_challenge.merge("qop" => "auth") }

    subject(:header_value) do
      params = described_class.compute(
        challenge: challenge,
        username:  username,
        password:  password,
        method:    method,
        uri:       uri
      )
      described_class.build_header(params)
    end

    it "produces a Digest header value" do
      expect(header_value).to start_with("Digest ")
    end

    it "contains the username" do
      expect(header_value).to include("username=\"#{username}\"")
    end

    it "contains the realm" do
      expect(header_value).to include("realm=\"#{realm}\"")
    end

    it "contains a non-empty response" do
      match = header_value.match(/response="([0-9a-f]{32})"/)
      expect(match).not_to be_nil
      expect(match[1]).not_to be_empty
    end
  end
end

# ---------------------------------------------------------------------------
# RFC 8760 — SHA-256 and SHA-512-256 algorithm support
# ---------------------------------------------------------------------------
RSpec.describe RSIP::Auth::DigestResponse, "RFC 8760 stronger algorithms" do
  let(:realm)    { "sip.example.com" }
  let(:nonce)    { "testnonce42" }
  let(:username) { "bob" }
  let(:password) { "hunter2" }
  let(:method)   { "INVITE" }
  let(:uri)      { "sip:alice@example.com" }
  let(:cnonce)   { "clientnonce01" }
  let(:nc)       { "00000001" }

  # SHA-256 — no qop
  describe ".compute with algorithm=SHA-256 (no qop)" do
    let(:challenge) { { "realm" => realm, "nonce" => nonce, "algorithm" => "SHA-256" } }
    subject(:params) do
      described_class.compute(challenge: challenge, username: username,
                              password: password, method: method, uri: uri,
                              cnonce: cnonce, nc: nc)
    end

    it "sets algorithm to SHA-256" do
      expect(params["algorithm"]).to eq("SHA-256")
    end

    it "computes response as SHA-256(HA1:nonce:HA2)" do
      ha1      = Digest::SHA256.hexdigest("#{username}:#{realm}:#{password}")
      ha2      = Digest::SHA256.hexdigest("#{method}:#{uri}")
      expected = Digest::SHA256.hexdigest("#{ha1}:#{nonce}:#{ha2}")
      expect(params["response"]).to eq(expected)
    end

    it "response is 64 hex chars (256-bit)" do
      expect(params["response"]).to match(/\A[0-9a-f]{64}\z/)
    end

    it "does not include qop, nc, or cnonce when no qop in challenge" do
      expect(params).not_to include("qop", "nc", "cnonce")
    end
  end

  # SHA-256 — with qop=auth
  describe ".compute with algorithm=SHA-256 and qop=auth" do
    let(:challenge) do
      { "realm" => realm, "nonce" => nonce, "algorithm" => "SHA-256", "qop" => "auth" }
    end
    subject(:params) do
      described_class.compute(challenge: challenge, username: username,
                              password: password, method: method, uri: uri,
                              cnonce: cnonce, nc: nc)
    end

    it "includes qop, nc, and cnonce" do
      expect(params).to include("qop", "nc", "cnonce")
    end

    it "computes response using SHA-256 with qop formula" do
      ha1      = Digest::SHA256.hexdigest("#{username}:#{realm}:#{password}")
      ha2      = Digest::SHA256.hexdigest("#{method}:#{uri}")
      expected = Digest::SHA256.hexdigest("#{ha1}:#{nonce}:#{nc}:#{cnonce}:auth:#{ha2}")
      expect(params["response"]).to eq(expected)
    end
  end

  # SHA-256-sess
  describe ".compute with algorithm=SHA-256-sess" do
    let(:challenge) do
      { "realm" => realm, "nonce" => nonce, "algorithm" => "SHA-256-sess", "qop" => "auth" }
    end
    subject(:params) do
      described_class.compute(challenge: challenge, username: username,
                              password: password, method: method, uri: uri,
                              cnonce: cnonce, nc: nc)
    end

    it "computes HA1 as SHA-256(SHA-256(user:realm:pass):nonce:cnonce)" do
      base_ha1 = Digest::SHA256.hexdigest("#{username}:#{realm}:#{password}")
      ha1      = Digest::SHA256.hexdigest("#{base_ha1}:#{nonce}:#{cnonce}")
      ha2      = Digest::SHA256.hexdigest("#{method}:#{uri}")
      expected = Digest::SHA256.hexdigest("#{ha1}:#{nonce}:#{nc}:#{cnonce}:auth:#{ha2}")
      expect(params["response"]).to eq(expected)
    end
  end

  # SHA-512-256
  describe ".compute with algorithm=SHA-512-256 (no qop)" do
    let(:challenge) { { "realm" => realm, "nonce" => nonce, "algorithm" => "SHA-512-256" } }
    subject(:params) do
      described_class.compute(challenge: challenge, username: username,
                              password: password, method: method, uri: uri,
                              cnonce: cnonce, nc: nc)
    end

    it "sets algorithm to SHA-512-256" do
      expect(params["algorithm"]).to eq("SHA-512-256")
    end

    it "response is 64 hex chars (256-bit truncated SHA-512)" do
      expect(params["response"]).to match(/\A[0-9a-f]{64}\z/)
    end
  end

  # Unsupported algorithm
  describe ".compute with unsupported algorithm" do
    let(:challenge) { { "realm" => realm, "nonce" => nonce, "algorithm" => "MD7" } }

    it "raises ArgumentError" do
      expect do
        described_class.compute(challenge: challenge, username: username,
                                password: password, method: method, uri: uri)
      end.to raise_error(ArgumentError, /unsupported digest algorithm/i)
    end
  end

  # Round-trip: challenge with SHA-256, response built and header formatted
  describe "full round-trip: SHA-256 challenge -> response -> header" do
    it "produces a parseable Digest Authorization header value" do
      challenge_params = RSIP::Auth::DigestChallenge.generate(
        realm: realm, algorithm: "SHA-256", qop: "auth"
      )
      response_params = described_class.compute(
        challenge: challenge_params,
        username:  username,
        password:  password,
        method:    method,
        uri:       uri
      )
      header = described_class.build_header(response_params)
      expect(header).to start_with("Digest ")
      expect(header).to include("algorithm=SHA-256")
      expect(header).to match(/response="[0-9a-f]{64}"/)
    end
  end
end
