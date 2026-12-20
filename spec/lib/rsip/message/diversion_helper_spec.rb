require "spec_helper"

include RSIP::Message

describe RSIP::Message::DiversionHelper do
  def parse_request(headers = [])
    raw = +"INVITE sip:bob@example.com SIP/2.0\r\n"
    raw << "From: <sip:alice@example.com>;tag=a1\r\n"
    raw << "To: <sip:bob@example.com>\r\n"
    raw << "Call-ID: diversion@example.com\r\n"
    raw << "CSeq: 1 INVITE\r\n"
    headers.each { |header| raw << "#{header}\r\n" }
    raw << "Content-Length: 0\r\n\r\n"
    RSIP::Message.parse(raw)
  end

  describe ".entries" do
    # RFC 5806 Section 3.1: the Diversion header carries the Request-URI from
    # before the diversion. RFC 5806 Section 4: its parameters are reason,
    # counter, limit, privacy, and screen.
    it "parses the diverted URI and its parameters" do
      request = parse_request(
        ["Diversion: <sip:alice@example.com>;reason=user-busy;counter=2;limit=5;privacy=full;screen=yes"]
      )

      expect(DiversionHelper.entries(request)).to eq([
        {
          "uri" => "sip:alice@example.com",
          "reason" => "user-busy",
          "counter" => 2,
          "limit" => 5,
          "privacy" => "full",
          "screen" => "yes"
        }
      ])
    end

    # RFC 5806 Section 4: Diversion = "Diversion" ":" 1#(name-addr *(";" params)),
    # so one header value may carry several diversions.
    it "keeps multiple diversions in header order" do
      request = parse_request(
        ["Diversion: <sip:a@example.com>;counter=2, <sip:b@example.com>;counter=1"]
      )

      values = DiversionHelper.entries(request).map { |entry| entry.values_at("uri", "counter") }
      expect(values).to eq([["sip:a@example.com", 2], ["sip:b@example.com", 1]])
    end
  end

  describe ".add_diversion" do
    # RFC 5806 Section 3.1: the Diversion header MUST contain the Request-URI of
    # the request prior to the diversion, and SHOULD carry the reason.
    it "appends a Diversion header carrying the pre-diversion URI" do
      headers = []
      DiversionHelper.add_diversion(headers, "sip:alice@example.com", reason: "no-answer", counter: 1)

      expect(headers.first).to be_an_instance_of(Header::DiversionHeader)
      expect(headers.first.value).to eq("<sip:alice@example.com>;reason=no-answer;counter=1")
    end

    it "emits only the parameters it is given" do
      headers = []
      DiversionHelper.add_diversion(headers, "sip:alice@example.com", counter: 2)

      expect(headers.first.value).to eq("<sip:alice@example.com>;counter=2")
    end

    # RFC 5806 Section 4: diversion-counter and diversion-limit are 1*2DIGIT, so
    # the builder refuses a value the parser would reject.
    it "rejects a counter or limit outside the 1*2DIGIT range" do
      headers = []

      expect { DiversionHelper.add_diversion(headers, "sip:alice@example.com", counter: 100) }.to raise_error(ArgumentError)
      expect { DiversionHelper.add_diversion(headers, "sip:alice@example.com", limit: 100) }.to raise_error(ArgumentError)
    end
  end
end
