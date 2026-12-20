require "spec_helper"

include RSIP::Message

describe RSIP::Message::HistoryInfoHelper do
  def parse_request(headers = [])
    raw = +"INVITE sip:bob@example.com SIP/2.0\r\n"
    raw << "From: <sip:alice@example.com>;tag=a1\r\n"
    raw << "To: <sip:bob@example.com>\r\n"
    raw << "Call-ID: history-info@example.com\r\n"
    raw << "CSeq: 1 INVITE\r\n"
    headers.each { |header| raw << "#{header}\r\n" }
    raw << "Content-Length: 0\r\n\r\n"
    RSIP::Message.parse(raw)
  end

  describe ".entries" do
    # RFC 7044 Section 5:
    #   History-Info = "History-Info" HCOLON hi-entry *(COMMA hi-entry)
    #   hi-entry = hi-targeted-to-uri *(SEMI hi-param)
    #   hi-param = hi-index / hi-target-param / hi-extension
    # RFC 7044 Section 5: an implementation that does not understand an
    # hi-extension MUST ignore it.
    it "parses the target URI and index, dropping extension parameters" do
      request = parse_request(["History-Info: <sip:alice@example.com>;index=1;foo=bar"])

      expect(HistoryInfoHelper.entries(request)).to eq([
        { "uri" => "sip:alice@example.com", "index" => "1", "rc" => nil, "mp" => nil, "np" => nil }
      ])
    end

    # RFC 7044 Section 5: rc, mp, and np each carry the hi-index of the entry
    # whose Request-URI was retargeted. RFC 3261 Section 7.3 allows several
    # History-Info header fields; their order is chronological.
    it "captures rc, mp and np across repeated header fields in order" do
      request = parse_request(
        [
          "History-Info: <sip:a@example.com>;index=1",
          "History-Info: <sip:b@example.com>;index=1.1;mp=1",
          "History-Info: <sip:c@example.com>;index=1.2;rc=1.1",
          "History-Info: <sip:d@example.com>;index=1.3;np=1.2"
        ]
      )

      values = HistoryInfoHelper.entries(request).map { |entry| entry.values_at("index", "rc", "mp", "np") }
      expect(values).to eq([
        ["1", nil, nil, nil],
        ["1.1", nil, "1", nil],
        ["1.2", "1.1", nil, nil],
        ["1.3", nil, nil, "1.2"]
      ])
    end

    # RFC 7044 Section 5: index-val = number *("." number), so a non-numeric
    # component is not a valid index.
    it "rejects an index value that is not a valid index-val" do
      request = parse_request(["History-Info: <sip:a@example.com>;index=1.x"])

      expect(HistoryInfoHelper.entries(request).first["index"]).to be_nil
    end
  end
end
