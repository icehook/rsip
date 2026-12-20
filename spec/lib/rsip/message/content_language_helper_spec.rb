require "spec_helper"

include RSIP::Message

describe RSIP::Message::ContentLanguageHelper do
  def parse_request(headers = [])
    raw = +"INVITE sip:bob@example.com SIP/2.0\r\n"
    raw << "From: <sip:alice@example.com>;tag=a1\r\n"
    raw << "To: <sip:bob@example.com>\r\n"
    raw << "Call-ID: content-language@example.com\r\n"
    raw << "CSeq: 1 INVITE\r\n"
    headers.each { |header| raw << "#{header}\r\n" }
    raw << "Content-Length: 0\r\n\r\n"
    RSIP::Message.parse(raw)
  end

  describe ".tags" do
    # RFC 3066 Section 2.1: a language tag is a primary subtag followed by
    # optional subtags, and the header may list several tags.
    it "splits the tags of every header line" do
      request = parse_request(["Content-Language: fr-CA, en", "Content-Language: es"])

      expect(ContentLanguageHelper.tags(request)).to eq(["fr-CA", "en", "es"])
    end
  end

  describe ".valid_tags and .invalid_tags" do
    # RFC 3066 Section 2.1: Primary-subtag = 1*8ALPHA and Subtag = 1*8(ALPHA / DIGIT).
    it "accepts primary tags and alphanumeric subtags of up to eight characters" do
      request = parse_request(["Content-Language: fr, fr-CA, es-419, sl-rozaj-biske-1994"])

      expect(ContentLanguageHelper.valid_tags(request)).to eq(%w[fr fr-CA es-419 sl-rozaj-biske-1994])
      expect(ContentLanguageHelper.invalid_tags(request)).to eq([])
    end

    it "reports tags that break the grammar" do
      request = parse_request(["Content-Language: 123, toolongtag, en-, fr-FR-"])

      expect(ContentLanguageHelper.valid_tags(request)).to eq([])
      expect(ContentLanguageHelper.invalid_tags(request)).to eq(["123", "toolongtag", "en-", "fr-FR-"])
    end

    it "returns empty lists when the header is absent" do
      request = parse_request

      expect(ContentLanguageHelper.tags(request)).to eq([])
      expect(ContentLanguageHelper.invalid_tags(request)).to eq([])
    end
  end
end
