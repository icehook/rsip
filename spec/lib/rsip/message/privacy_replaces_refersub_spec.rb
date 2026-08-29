require "spec_helper"
require_relative "../../../../lib/rsip/message/privacy_helper"
require_relative "../../../../lib/rsip/message/replaces_helper"
require_relative "../../../../lib/rsip/message/refer_sub_helper"

include RSIP::Message

describe RSIP::Message::PrivacyHelper do
  def parse_request(headers = [])
    raw = +"INVITE sip:bob@example.com SIP/2.0\r\n"
    raw << "From: <sip:alice@example.com>;tag=a1\r\n"
    raw << "To: <sip:bob@example.com>\r\n"
    raw << "Call-ID: helper-spec@example.com\r\n"
    raw << "CSeq: 1 INVITE\r\n"
    headers.each do |header|
      raw << "#{header}\r\n"
    end
    raw << "Content-Length: 0\r\n\r\n"
    RSIP::Message.parse(raw)
  end

  describe ".privacy_types" do
    # RFC 3323 Section 4.2: Privacy-hdr = "Privacy" HCOLON priv-value *(";" priv-value)
    it "splits on the RFC 3323 semicolon separator" do
      request = parse_request(["Privacy: ID;header;session"])

      expect(PrivacyHelper.privacy_types(request)).to eq(%w[id header session])
    end

    it "tolerates a comma separator as a sender error" do
      request = parse_request(["Privacy: ID, header, session"])

      expect(PrivacyHelper.privacy_types(request)).to eq(%w[id header session])
    end

    it "handles surrounding whitespace around semicolons" do
      request = parse_request(["Privacy:  user ; critical "])

      expect(PrivacyHelper.privacy_types(request)).to eq(%w[user critical])
    end

    it "collects tokens across repeated Privacy headers" do
      request = parse_request(["Privacy: id", "Privacy: critical"])

      expect(PrivacyHelper.privacy_types(request)).to eq(%w[id critical])
    end

    it "returns an empty array when the header is absent" do
      request = parse_request

      expect(PrivacyHelper.privacy_types(request)).to eq([])
    end
  end

  describe ".private?" do
    it "returns true when privacy types other than none are present" do
      request = parse_request(["Privacy: id;critical"])

      expect(PrivacyHelper.private?(request)).to eq(true)
    end

    it "returns false when privacy is none" do
      request = parse_request(["Privacy: none"])

      expect(PrivacyHelper.private?(request)).to eq(false)
    end

    it "returns false when none appears with other tokens" do
      request = parse_request(["Privacy: none;id"])

      expect(PrivacyHelper.private?(request)).to eq(false)
    end
  end

  describe ".id_privacy?" do
    # RFC 3325 Section 9.3 adds "id" as a priv-value.
    it "returns true when the id token is present" do
      request = parse_request(["Privacy: user;id"])

      expect(PrivacyHelper.id_privacy?(request)).to eq(true)
    end

    it "returns true for a single id token" do
      request = parse_request(["Privacy: id"])

      expect(PrivacyHelper.id_privacy?(request)).to eq(true)
    end

    it "returns false when the id token is absent" do
      request = parse_request(["Privacy: header"])

      expect(PrivacyHelper.id_privacy?(request)).to eq(false)
    end

    it "does not treat a semicolon-joined value as one opaque token" do
      request = parse_request(["Privacy: id;header"])

      expect(PrivacyHelper.id_privacy?(request)).to eq(true)
      expect(PrivacyHelper.privacy_types(request)).to eq(%w[id header])
    end
  end

  describe ".add_privacy" do
    it "appends a Privacy header joined with the RFC 3323 separator" do
      headers = []

      header = PrivacyHelper.add_privacy(headers, "id", :critical)

      expect(header.key).to eq("Privacy")
      expect(header.value).to eq("id;critical")
      expect(headers).to eq([header])
    end

    it "round-trips through privacy_types" do
      headers = []
      PrivacyHelper.add_privacy(headers, "id", "header")

      raw = +"INVITE sip:bob@example.com SIP/2.0\r\n"
      raw << "From: <sip:alice@example.com>;tag=a1\r\n"
      raw << "To: <sip:bob@example.com>\r\n"
      raw << "Call-ID: helper-spec@example.com\r\n"
      raw << "CSeq: 1 INVITE\r\n"
      raw << "#{headers.first.key}: #{headers.first.value}\r\n"
      raw << "Content-Length: 0\r\n\r\n"

      expect(PrivacyHelper.privacy_types(RSIP::Message.parse(raw))).to eq(%w[id header])
    end
  end
end

describe RSIP::Message::ReplacesHelper do
  def parse_request(headers = [])
    raw = +"INVITE sip:bob@example.com SIP/2.0\r\n"
    raw << "From: <sip:alice@example.com>;tag=a1\r\n"
    raw << "To: <sip:bob@example.com>\r\n"
    raw << "Call-ID: helper-spec@example.com\r\n"
    raw << "CSeq: 1 INVITE\r\n"
    headers.each do |header|
      raw << "#{header}\r\n"
    end
    raw << "Content-Length: 0\r\n\r\n"
    RSIP::Message.parse(raw)
  end

  describe ".replaces_params" do
    it "parses call-id, tags, and early-only" do
      request = parse_request(["Replaces: abc123@example.com;to-tag=to1;from-tag=from1;early-only"])

      expect(ReplacesHelper.replaces_params(request)).to eq(
        "call_id" => "abc123@example.com",
        "to_tag" => "to1",
        "from_tag" => "from1",
        "early_only" => true
      )
    end

    it "returns false for early_only when absent" do
      request = parse_request(["Replaces: abc123@example.com;to-tag=to1;from-tag=from1"])

      expect(ReplacesHelper.replaces_params(request)["early_only"]).to eq(false)
    end

    it "returns nil when the header is absent" do
      request = parse_request

      expect(ReplacesHelper.replaces_params(request)).to be_nil
    end
  end

  describe ".has_replaces?" do
    it "returns true when a Replaces header is present" do
      request = parse_request(["Replaces: abc123@example.com;to-tag=to1;from-tag=from1"])

      expect(ReplacesHelper.has_replaces?(request)).to eq(true)
    end

    it "returns false when a Replaces header is absent" do
      request = parse_request

      expect(ReplacesHelper.has_replaces?(request)).to eq(false)
    end
  end

  describe ".build_replaces_value" do
    it "builds a Replaces value without early-only by default" do
      expect(ReplacesHelper.build_replaces_value("abc123@example.com", :to_tag => "to1", :from_tag => "from1")).to eq(
        "abc123@example.com;to-tag=to1;from-tag=from1"
      )
    end

    it "appends early-only when requested" do
      expect(ReplacesHelper.build_replaces_value("abc123@example.com", :to_tag => "to1", :from_tag => "from1", :early_only => true)).to eq(
        "abc123@example.com;to-tag=to1;from-tag=from1;early-only"
      )
    end
  end

  describe ".add_replaces" do
    it "appends a Replaces header and returns it" do
      headers = []

      header = ReplacesHelper.add_replaces(headers, "abc123@example.com", :to_tag => "to1", :from_tag => "from1", :early_only => true)

      expect(header.key).to eq("Replaces")
      expect(header.value).to eq("abc123@example.com;to-tag=to1;from-tag=from1;early-only")
      expect(headers).to eq([header])
    end
  end
end

describe RSIP::Message::ReferSubHelper do
  def parse_request(headers = [])
    raw = +"REFER sip:bob@example.com SIP/2.0\r\n"
    raw << "From: <sip:alice@example.com>;tag=a1\r\n"
    raw << "To: <sip:bob@example.com>\r\n"
    raw << "Call-ID: helper-spec@example.com\r\n"
    raw << "CSeq: 1 REFER\r\n"
    headers.each do |header|
      raw << "#{header}\r\n"
    end
    raw << "Content-Length: 0\r\n\r\n"
    RSIP::Message.parse(raw)
  end

  describe ".refer_sub_suppressed?" do
    it "returns true when Refer-Sub is false" do
      request = parse_request(["Refer-Sub: FALSE"])

      expect(ReferSubHelper.refer_sub_suppressed?(request)).to eq(true)
    end

    it "returns false when Refer-Sub is true" do
      request = parse_request(["Refer-Sub: true"])

      expect(ReferSubHelper.refer_sub_suppressed?(request)).to eq(false)
    end

    it "returns false when Refer-Sub is absent" do
      request = parse_request

      expect(ReferSubHelper.refer_sub_suppressed?(request)).to eq(false)
    end
  end

  describe ".add_refer_sub" do
    it "appends a Refer-Sub header and returns it" do
      headers = []

      header = ReferSubHelper.add_refer_sub(headers, "true")

      expect(header.key).to eq("Refer-Sub")
      expect(header.value).to eq("true")
      expect(headers).to eq([header])
    end
  end

  describe ".suppress_subscription" do
    it "appends Refer-Sub false and returns the header" do
      headers = []

      header = ReferSubHelper.suppress_subscription(headers)

      expect(header.key).to eq("Refer-Sub")
      expect(header.value).to eq("false")
      expect(headers).to eq([header])
    end
  end
end
