require "spec_helper"

include RSIP::Message

describe "P-Early-Media header field (RFC 5009)" do
  # RFC 5009 Section 9:
  #   P-Early-Media = "P-Early-Media" HCOLON [ em-param *(COMMA em-param) ]
  it "parses as a typed header with comma-separated parameters" do
    header = Header.parse_line("P-Early-Media: sendonly,recvonly")

    expect(header).to be_an_instance_of(Header::PEarlyMediaHeader)
    expect(header.default_name).to eq("P-Early-Media")
    expect(header.parsed_value.to_plain).to eq(%w[sendonly recvonly])
  end
end

describe RSIP::Message::EarlyMediaHelper do
  def parse_request(headers = [])
    raw = +"INVITE sip:bob@example.com SIP/2.0\r\n"
    raw << "From: <sip:alice@example.com>;tag=a1\r\n"
    raw << "To: <sip:bob@example.com>\r\n"
    raw << "Call-ID: early-media@example.com\r\n"
    raw << "CSeq: 1 INVITE\r\n"
    headers.each { |header| raw << "#{header}\r\n" }
    raw << "Content-Length: 0\r\n\r\n"
    RSIP::Message.parse(raw)
  end

  describe ".directions" do
    # RFC 5009 Section 8: unrecognized parameters SHALL be silently discarded,
    # and non-direction parameters are ignored for early media authorization.
    it "keeps direction parameters in order and discards every other parameter" do
      request = parse_request(["P-Early-Media: sendonly,foo,gated,recvonly,supported"])

      expect(EarlyMediaHelper.directions(request)).to eq(%w[sendonly recvonly])
    end
  end

  describe ".gated?" do
    # RFC 5009 Section 8: the "gated" non-direction parameter reports that a
    # network entity on the path towards the UAS is already gating early media.
    it "reports the gated parameter across repeated header lines" do
      request = parse_request(["P-Early-Media: sendonly", "P-Early-Media: gated"])

      expect(EarlyMediaHelper.gated?(request)).to eq(true)
    end

    it "returns false when the parameter is absent" do
      request = parse_request(["P-Early-Media: sendonly,recvonly"])

      expect(EarlyMediaHelper.gated?(request)).to eq(false)
    end
  end

  describe ".authorization_request?" do
    # RFC 5009 Section 8: a message containing a P-Early-Media header field with
    # no recognized direction parameter SHALL NOT be interpreted as an early
    # media authorization request.
    it "returns false when the header carries no direction parameter" do
      request = parse_request(["P-Early-Media: gated,supported,foo"])

      expect(EarlyMediaHelper.authorization_request?(request)).to eq(false)
    end

    it "returns true when the header carries a direction parameter" do
      request = parse_request(["P-Early-Media: recvonly"])

      expect(EarlyMediaHelper.authorization_request?(request)).to eq(true)
    end

    it "returns false when the header field is absent" do
      expect(EarlyMediaHelper.authorization_request?(parse_request)).to eq(false)
    end
  end

  describe ".directions_for" do
    # RFC 5009 Section 8: if there are more direction parameters than media
    # lines, the excess SHALL be silently discarded.
    it "discards direction parameters beyond the media line count" do
      request = parse_request(["P-Early-Media: sendonly,recvonly,inactive"])

      expect(EarlyMediaHelper.directions_for(request, 2)).to eq(%w[sendonly recvonly])
    end

    # RFC 5009 Section 8: if there are fewer direction parameters than media
    # lines, the value of the last direction parameter SHALL apply to all the
    # remaining media lines.
    it "repeats the last direction parameter across the remaining media lines" do
      request = parse_request(["P-Early-Media: sendonly,inactive"])

      expect(EarlyMediaHelper.directions_for(request, 4)).to eq(%w[sendonly inactive inactive inactive])
    end

    it "returns an empty list when the header carries no direction parameter" do
      request = parse_request(["P-Early-Media: gated"])

      expect(EarlyMediaHelper.directions_for(request, 2)).to eq([])
    end
  end

  describe ".add_early_media" do
    # RFC 5009 Section 8: when included, the "gated" parameter SHALL come after
    # all direction parameters in the parameter list.
    # RFC 5009 Section 9: em-params are separated by commas.
    it "appends a header with the direction parameters first and gated last" do
      headers = []
      EarlyMediaHelper.add_early_media(headers, "sendonly", "recvonly", gated: true)

      expect(headers.first).to be_an_instance_of(Header::PEarlyMediaHeader)
      expect(headers.first.default_name).to eq("P-Early-Media")
      expect(headers.first.value).to eq("sendonly,recvonly,gated")
    end

    it "omits the gated parameter unless requested" do
      headers = []
      EarlyMediaHelper.add_early_media(headers, "inactive")

      expect(headers.first.value).to eq("inactive")
    end
  end
end
