require "spec_helper"

include RSIP::Message

describe RSIP::Message::TrustedIdentityHelper do
  def parse_request(headers = [])
    raw = +"INVITE sip:bob@example.com SIP/2.0\r\n"
    raw << "From: <sip:alice@example.com>;tag=a1\r\n"
    raw << "To: <sip:bob@example.com>\r\n"
    raw << "Call-ID: asserted@example.com\r\n"
    raw << "CSeq: 1 INVITE\r\n"
    headers.each { |header| raw << "#{header}\r\n" }
    raw << "Content-Length: 0\r\n\r\n"
    RSIP::Message.parse(raw)
  end

  describe ".valid_identity?" do
    # RFC 3325 Section 9.1: one value MUST be a sip, sips, or tel URI, and with
    # two values one MUST be sip or sips and the other tel.
    it "accepts one identity or one signalling and one telephone URI" do
      expect(TrustedIdentityHelper.valid_identity?(["sip:alice@example.com"])).to eq(true)
      expect(TrustedIdentityHelper.valid_identity?(["tel:+14075550134"])).to eq(true)
      expect(TrustedIdentityHelper.valid_identity?(["sip:alice@example.com", "tel:+14075550134"])).to eq(true)
      expect(TrustedIdentityHelper.valid_identity?(["tel:+14075550134", "sips:alice@example.com"])).to eq(true)
    end

    it "rejects two signalling URIs, a third value, and an empty list" do
      expect(TrustedIdentityHelper.valid_identity?(["sip:a@example.com", "sips:b@example.com"])).to eq(false)
      expect(TrustedIdentityHelper.valid_identity?(["sip:a@example.com", "tel:+1", "tel:+2"])).to eq(false)
      expect(TrustedIdentityHelper.valid_identity?([])).to eq(false)
    end
  end

  describe ".asserted_identities" do
    it "reads every value across header lines" do
      request = parse_request(
        [
          "P-Asserted-Identity: <sip:alice@example.com>",
          "P-Asserted-Identity: <tel:+14075550134>"
        ]
      )

      values = TrustedIdentityHelper.asserted_identities(request).map(&:full)
      expect(values).to eq(["sip:alice@example.com", "tel:+14075550134"])
    end
  end

  describe ".strip_asserted and .strip_preferred" do
    # RFC 3325 Section 6: the proxy MUST remove the user-provided
    # P-Preferred-Identity header from any message it forwards. Section 7 gives
    # the conditions under which P-Asserted-Identity goes too.
    it "removes both identity headers and leaves the rest" do
      headers = [
        Header.parse_line("P-Asserted-Identity: <sip:alice@example.com>"),
        Header.parse_line("P-Preferred-Identity: <sip:alice@example.com>"),
        Header.parse_line("Contact: <sip:alice@192.0.2.10>")
      ]

      TrustedIdentityHelper.strip_asserted(headers)
      TrustedIdentityHelper.strip_preferred(headers)

      expect(headers.map { |header| header.key.to_s.downcase }).to eq(["contact"])
    end
  end

  describe ".keep_asserted?" do
    # RFC 3325 Section 7: with the "id" privacy token a proxy MUST remove the
    # P-Asserted-Identity values before forwarding to an untrusted element, and
    # "none" forbids that removal.
    it "keeps the identity for a trusted next hop" do
      expect(TrustedIdentityHelper.keep_asserted?(:trusted_next_hop => true, :privacy_values => ["id"])).to eq(true)
    end

    it "removes the identity for an untrusted next hop when id privacy is requested" do
      expect(TrustedIdentityHelper.keep_asserted?(:trusted_next_hop => false, :privacy_values => ["id"])).to eq(false)
    end

    it "honors id privacy for an untrusted next hop even when the list also contains none" do
      expect(TrustedIdentityHelper.keep_asserted?(:trusted_next_hop => false, :privacy_values => %w[none ID])).to eq(false)
    end

    it "keeps the identity when privacy is none or unrequested" do
      expect(TrustedIdentityHelper.keep_asserted?(:trusted_next_hop => false, :privacy_values => ["none"])).to eq(true)
      expect(TrustedIdentityHelper.keep_asserted?(:trusted_next_hop => false, :privacy_values => [])).to eq(true)
    end
  end

  describe ".sanitize_untrusted" do
    # RFC 3325 Section 5: when the message came from an element the proxy does not
    # trust and it carries a P-Asserted-Identity, the proxy MUST replace that URI
    # with a single proven URI of the same scheme, or remove the header field.
    it "replaces the asserted identities with the authenticated identity" do
      headers = [
        Header.parse_line("P-Asserted-Identity: <sip:mallory@evil.example.com>"),
        Header.parse_line("Contact: <sip:alice@192.0.2.10>")
      ]

      TrustedIdentityHelper.sanitize_untrusted(headers, "sip:alice@example.com")

      values = headers.select { |header| header.key.to_s.downcase == "p-asserted-identity" }.map(&:value)
      expect(values).to eq(["<sip:alice@example.com>"])
    end

    it "removes the header when authentication produced no identity" do
      headers = [Header.parse_line("P-Asserted-Identity: <sip:mallory@evil.example.com>")]

      TrustedIdentityHelper.sanitize_untrusted(headers, nil)

      expect(headers).to be_empty
    end
  end

  describe ".asserted_identity" do
    # RFC 3325 Section 8: a UAS that receives the header from an element it does
    # not trust MUST NOT use the value.
    it "withholds the identity when the source is not trusted" do
      request = parse_request(["P-Asserted-Identity: <sip:alice@example.com>"])

      expect(TrustedIdentityHelper.asserted_identity(request, :trusted_source => false)).to be_nil
      expect(TrustedIdentityHelper.asserted_identity(request, :trusted_source => true).full).to eq("sip:alice@example.com")
    end
  end
end
