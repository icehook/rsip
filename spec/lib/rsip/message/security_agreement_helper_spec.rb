require "spec_helper"

include RSIP::Message

describe RSIP::Message::SecurityAgreementHelper do
  def parse_response(headers = [])
    raw = +"SIP/2.0 494 Security Agreement Required\r\n"
    raw << "Via: SIP/2.0/UDP pc33.atlanta.com;branch=z9hG4bKnashds8\r\n"
    raw << "From: <sip:alice@example.com>;tag=a1\r\n"
    raw << "To: <sip:bob@example.com>;tag=b1\r\n"
    raw << "Call-ID: sec-agree@example.com\r\n"
    raw << "CSeq: 1 INVITE\r\n"
    headers.each { |header| raw << "#{header}\r\n" }
    raw << "Content-Length: 0\r\n\r\n"
    RSIP::Message.parse(raw)
  end

  describe ".mechanisms" do
    # RFC 3329 Section 2.2: security mechanisms carry parameters, including the
    # qvalue that orders preferences.
    it "reads mechanism names, parameters, and q values from a security header" do
      response = parse_response(["Security-Server: ipsec-3gpp;q=0.5;alg=hmac-md5-96, tls;q=1.0"])

      expect(SecurityAgreementHelper.mechanisms(response, "security-server")).to eq([
        { "mechanism" => "ipsec-3gpp", "params" => { "q" => "0.5", "alg" => "hmac-md5-96" }, "q" => 0.5 },
        { "mechanism" => "tls", "params" => { "q" => "1.0" }, "q" => 1.0 }
      ])
    end

    it "returns an empty list when the header is absent" do
      expect(SecurityAgreementHelper.mechanisms(parse_response, "security-server")).to eq([])
    end
  end

  describe ".select" do
    # RFC 3329 Section 2.3.1: on receiving the Security-Server list, the client
    # MUST choose the mechanism in that list with the highest q value among the
    # mechanisms it knows.
    it "returns the highest-q mechanism that the client also supports" do
      server = [
        { "mechanism" => "ipsec-3gpp", "params" => { "q" => "0.8" }, "q" => 0.8 },
        { "mechanism" => "tls", "params" => { "q" => "1.0" }, "q" => 1.0 }
      ]
      client = [
        { "mechanism" => "ipsec-3gpp", "params" => {}, "q" => 1.0 },
        { "mechanism" => "tls", "params" => {}, "q" => 0.5 }
      ]

      expect(SecurityAgreementHelper.select(server, client).fetch("mechanism")).to eq("tls")
    end

    it "ignores supported mechanisms with invalid q values and defaults a missing q" do
      server = SecurityAgreementHelper.mechanisms(
        parse_response(["Security-Server: tls;q=1.1, digest;q=unknown, ipsec-ike;q=-0.1, ipsec-3gpp"]),
        "security-server"
      )
      client = SecurityAgreementHelper.mechanisms(
        parse_response(["Security-Client: tls, digest, ipsec-ike, ipsec-3gpp"]), "security-client"
      )

      expect(SecurityAgreementHelper.select(server, client)).to include("mechanism" => "ipsec-3gpp", "q" => 1.0)
      expect(SecurityAgreementHelper.select(server, client.first(3))).to be_nil
    end

    it "returns nil when the lists share no mechanism" do
      server = [{ "mechanism" => "tls", "params" => {}, "q" => 1.0 }]
      client = [{ "mechanism" => "ipsec-3gpp", "params" => {}, "q" => 1.0 }]

      expect(SecurityAgreementHelper.select(server, client)).to be_nil
    end
  end

  describe ".verified?" do
    # RFC 3329 Section 2.3.1: the server MUST check that the Security-Verify list
    # corresponds to its static list. Both lists must contain the same mechanisms
    # in the same order, and each mechanism's parameters must have the same value.
    it "accepts a Security-Verify list identical to the server list" do
      server = SecurityAgreementHelper.mechanisms(
        parse_response(["Security-Server: ipsec-3gpp;q=0.5;alg=hmac-md5-96"]), "security-server"
      )
      verify = SecurityAgreementHelper.mechanisms(
        parse_response(["Security-Verify: ipsec-3gpp;q=0.5;alg=hmac-md5-96"]), "security-verify"
      )

      expect(SecurityAgreementHelper.verified?(verify, server)).to eq(true)
    end

    it "rejects lists containing a matching but invalid q value" do
      server = SecurityAgreementHelper.mechanisms(
        parse_response(["Security-Server: tls;q=1.1"]), "security-server"
      )
      verify = SecurityAgreementHelper.mechanisms(
        parse_response(["Security-Verify: tls;q=1.1"]), "security-verify"
      )

      expect(SecurityAgreementHelper.verified?(verify, server)).to eq(false)
    end

    it "rejects a list in a different order" do
      server = SecurityAgreementHelper.mechanisms(
        parse_response(["Security-Server: tls, ipsec-3gpp"]), "security-server"
      )
      verify = SecurityAgreementHelper.mechanisms(
        parse_response(["Security-Verify: ipsec-3gpp, tls"]), "security-verify"
      )

      expect(SecurityAgreementHelper.verified?(verify, server)).to eq(false)
    end

    it "rejects a mechanism whose parameter value differs" do
      server = SecurityAgreementHelper.mechanisms(
        parse_response(["Security-Server: ipsec-3gpp;alg=hmac-md5-96"]), "security-server"
      )
      verify = SecurityAgreementHelper.mechanisms(
        parse_response(["Security-Verify: ipsec-3gpp;alg=hmac-sha-1"]), "security-verify"
      )

      expect(SecurityAgreementHelper.verified?(verify, server)).to eq(false)
    end
  end

  describe ".strip_sec_agree" do
    # RFC 3329 Section 2.3.1: when the verify list is unmodified and the server is
    # a proxy, it MUST remove "sec-agree" from Require and Proxy-Require and
    # remove those header fields when no values remain.
    it "removes sec-agree and drops headers left empty" do
      headers = [
        Header.parse_line("Require: sec-agree"),
        Header.parse_line("Proxy-Require: sec-agree, path"),
        Header.parse_line("Security-Verify: tls")
      ]

      proxy_require = headers[1]
      expect(proxy_require.parsed_value.object).to eq(%w[sec-agree path])

      SecurityAgreementHelper.strip_sec_agree(headers)

      expect(headers.map(&:value)).to eq(["path", "tls"])
      expect(proxy_require.parsed_value.object).to eq(["path"])
    end
  end

  describe ".add_client_headers" do
    # RFC 3329 Section 2.3.1: the client MUST add a Security-Client header field
    # and MUST add both a Require and a Proxy-Require header field with the value
    # "sec-agree".
    it "adds the Security-Client list and the sec-agree option tags" do
      headers = [Header.parse_line("Require: path")]

      SecurityAgreementHelper.add_client_headers(
        headers, [{ "mechanism" => "tls", "params" => {}, "q" => 1.0 }]
      )

      by_key = headers.group_by { |header| header.key.to_s.downcase }
      expect(by_key["security-client"].first.value).to eq("tls")
      expect(by_key["require"].map(&:value)).to eq(["path", "sec-agree"])
      expect(by_key["proxy-require"].first.value).to eq("sec-agree")
    end

    it "does not duplicate an option tag the message already carries" do
      headers = [Header.parse_line("Require: sec-agree"), Header.parse_line("Proxy-Require: sec-agree")]

      SecurityAgreementHelper.add_client_headers(
        headers, [{ "mechanism" => "tls", "params" => {}, "q" => 1.0 }]
      )

      expect(headers.count { |header| header.key.to_s.downcase == "require" }).to eq(1)
      expect(headers.count { |header| header.key.to_s.downcase == "proxy-require" }).to eq(1)
    end
  end

  describe ".add_verify" do
    # RFC 3329 Section 2.3.1: subsequent requests MUST contain a Security-Verify
    # header field that mirrors the server's list.
    it "appends a Security-Verify header mirroring the server list" do
      headers = []

      SecurityAgreementHelper.add_verify(
        headers, [{ "mechanism" => "tls", "params" => { "q" => "1.0" }, "q" => 1.0 }]
      )

      expect(headers.first).to be_an_instance_of(Header::SecurityVerifyHeader)
      expect(headers.first.value).to eq("tls;q=1.0")
    end
  end

  describe ".add_security_server" do
    # RFC 3329 Section 2.3.1: the 494 response MUST include a Security-Server
    # header listing the server's mechanisms, even when none are shared.
    it "appends a Security-Server header listing the mechanisms" do
      headers = []
      SecurityAgreementHelper.add_security_server(
        headers, [{ "mechanism" => "tls", "params" => { "q" => "1.0" }, "q" => 1.0 }]
      )

      expect(headers.first).to be_an_instance_of(Header::SecurityServerHeader)
      expect(headers.first.value).to eq("tls;q=1.0")
    end
  end
end
