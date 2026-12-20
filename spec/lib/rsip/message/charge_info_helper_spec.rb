require "spec_helper"

include RSIP::Message

describe RSIP::Message::ChargeInfoHelper do
  def parse_request(headers = [])
    raw = +"INVITE sip:bob@example.com SIP/2.0\r\n"
    raw << "From: <sip:alice@example.com>;tag=a1\r\n"
    raw << "To: <sip:bob@example.com>\r\n"
    raw << "Call-ID: charge-info@example.com\r\n"
    raw << "CSeq: 1 INVITE\r\n"
    headers.each { |header| raw << "#{header}\r\n" }
    raw << "Content-Length: 0\r\n\r\n"
    RSIP::Message.parse(raw)
  end

  describe ".charge_uri" do
    # RFC 8496 Section 5.3: the value is a SIP or tel URI used as the billing
    # indicator.
    it "returns the charge identity URI" do
      request = parse_request(["P-Charge-Info: <sip:+14075550134@example.net;user=phone>"])

      expect(ChargeInfoHelper.charge_uri(request).full).to eq("sip:+14075550134@example.net;user=phone")
    end

    it "returns nil when the header is absent" do
      expect(ChargeInfoHelper.charge_uri(parse_request)).to be_nil
    end
  end

  describe ".forwardable?" do
    # RFC 8496 Section 5.2.1: the header MUST NOT be sent to an end-user UA.
    # Section 5.2.2: a proxy MUST remove it before sending to a UA that is not a
    # PSTN gateway or application server, when that role is known.
    it "refuses an end-user UA and allows the gateway roles" do
      expect(ChargeInfoHelper.forwardable?(:end_user_ua)).to eq(false)
      expect(ChargeInfoHelper.forwardable?(:pstn_gateway)).to eq(true)
      expect(ChargeInfoHelper.forwardable?(:application_server)).to eq(true)
    end

    it "allows forwarding when the recipient role is unknown" do
      expect(ChargeInfoHelper.forwardable?(nil)).to eq(true)
    end
  end

  describe ".insertable?" do
    # RFC 8496 Section 5.2.1: an end-user UA originating a message SHOULD NOT
    # insert the header field.
    it "refuses an end-user UA as originator" do
      expect(ChargeInfoHelper.insertable?(:end_user_ua)).to eq(false)
      expect(ChargeInfoHelper.insertable?(:pstn_gateway)).to eq(true)
    end
  end

  describe ".strip" do
    # RFC 8496 Section 5.2.1: the field must not reach an end-user UA.
    it "removes the P-Charge-Info header and leaves the rest" do
      headers = [
        Header.parse_line("P-Charge-Info: <sip:+14075550134@example.net>"),
        Header.parse_line("Contact: <sip:alice@192.0.2.10>")
      ]

      ChargeInfoHelper.strip(headers)

      expect(headers.map { |header| header.key.to_s.downcase }).to eq(["contact"])
    end
  end
end
