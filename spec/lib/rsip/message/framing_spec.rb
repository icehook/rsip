require "spec_helper"

describe RSIP::Message::Framing do
  describe ".frame_headers" do
    it "returns empty string for nil input" do
      RSIP::Message::Framing.frame_headers(nil).should == ""
    end

    it "returns empty string for empty array" do
      RSIP::Message::Framing.frame_headers([]).should == ""
    end

    it "frames a single string header with CRLF termination" do
      result = RSIP::Message::Framing.frame_headers(["Via: SIP/2.0/UDP 10.0.0.1"])
      result.should == "Via: SIP/2.0/UDP 10.0.0.1\r\n"
    end

    it "frames multiple string headers with CRLF between them and trailing CRLF" do
      headers = ["Via: SIP/2.0/UDP 10.0.0.1", "From: <sip:user@example.com>", "To: <sip:callee@example.com>"]
      result = RSIP::Message::Framing.frame_headers(headers)
      result.should == "Via: SIP/2.0/UDP 10.0.0.1\r\nFrom: <sip:user@example.com>\r\nTo: <sip:callee@example.com>\r\n"
    end

    it "frames header objects using #serialize" do
      header = RSIP::Message::Header::GenericHeader.new("Via", "SIP/2.0/UDP 10.0.0.1")
      result = RSIP::Message::Framing.frame_headers([header])
      result.should == "Via: SIP/2.0/UDP 10.0.0.1\r\n"
    end

    it "preserves header order (RFC 3261 Section 12.2)" do
      headers = ["From: <sip:a@example.com>", "To: <sip:b@example.com>", "Call-ID: abc123@example.com", "CSeq: 1 INVITE"]
      result = RSIP::Message::Framing.frame_headers(headers)
      result.should == "From: <sip:a@example.com>\r\nTo: <sip:b@example.com>\r\nCall-ID: abc123@example.com\r\nCSeq: 1 INVITE\r\n"
    end

    it "calls #serialize on header objects rather than #to_s" do
      header = double("header")
      allow(header).to receive(:respond_to?).with(:serialize).and_return(true)
      allow(header).to receive(:serialize).and_return("X-Custom: value")
      result = RSIP::Message::Framing.frame_headers([header])
      result.should == "X-Custom: value\r\n"
    end

    it "falls back to #to_s for objects without #serialize" do
      obj = Object.new
      def obj.to_s; "X-Raw: rawvalue"; end
      result = RSIP::Message::Framing.frame_headers([obj])
      result.should == "X-Raw: rawvalue\r\n"
    end
  end

  describe ".frame_body" do
    it "returns empty string when body_content is nil and content_length is nil" do
      RSIP::Message::Framing.frame_body(nil, nil).should == ""
    end

    it "returns empty string when body_content is nil and content_length is 0" do
      RSIP::Message::Framing.frame_body(nil, 0).should == ""
    end

    it "returns body as-is when content_length is nil" do
      RSIP::Message::Framing.frame_body("hello", nil).should == "hello"
    end

    it "returns body when body bytesize matches content_length" do
      body = "v=0\r\n"
      RSIP::Message::Framing.frame_body(body, body.bytesize).should == body
    end

    it "accepts content_length as a string" do
      body = "test"
      RSIP::Message::Framing.frame_body(body, "4").should == body
    end

    it "raises SIPParserError when body is shorter than content_length" do
      lambda {
        RSIP::Message::Framing.frame_body("short", 100)
      }.should raise_error(RSIP::SIPParserError, /Content-Length declares 100 but body is 5 bytes/)
    end

    it "raises SIPParserError when body is longer than content_length" do
      lambda {
        RSIP::Message::Framing.frame_body("longerbody", 4)
      }.should raise_error(RSIP::SIPParserError, /Content-Length declares 4 but body is 10 bytes/)
    end

    it "handles binary body bytes correctly" do
      body = "binary\x00\x01\x02"
      RSIP::Message::Framing.frame_body(body, body.bytesize).should == body
    end
  end

  describe ".validate_framing" do
    it "raises SIPParserError for nil input" do
      lambda {
        RSIP::Message::Framing.validate_framing(nil)
      }.should raise_error(RSIP::SIPParserError, /nil or empty/)
    end

    it "raises SIPParserError for empty string" do
      lambda {
        RSIP::Message::Framing.validate_framing("")
      }.should raise_error(RSIP::SIPParserError, /nil or empty/)
    end

    it "raises SIPParserError when CRLF CRLF separator is missing" do
      lambda {
        RSIP::Message::Framing.validate_framing("INVITE sip:user@example.com SIP/2.0\r\nVia: SIP/2.0/UDP 10.0.0.1")
      }.should raise_error(RSIP::SIPParserError, /CRLF CRLF/)
    end

    it "raises SIPParserError when no Request-Line or Status-Line is present" do
      lambda {
        RSIP::Message::Framing.validate_framing("\r\n\r\n")
      }.should raise_error(RSIP::SIPParserError, /Request-Line or Status-Line/)
    end

    it "returns true for a valid request with no body" do
      msg = "INVITE sip:user@example.com SIP/2.0\r\nVia: SIP/2.0/UDP 10.0.0.1\r\n\r\n"
      RSIP::Message::Framing.validate_framing(msg).should == true
    end

    it "returns true for a valid response with no body" do
      msg = "SIP/2.0 200 OK\r\nVia: SIP/2.0/UDP 10.0.0.1\r\n\r\n"
      RSIP::Message::Framing.validate_framing(msg).should == true
    end

    it "returns true when Content-Length matches body exactly" do
      body = "v=0\r\n"
      msg = "INVITE sip:user@example.com SIP/2.0\r\nContent-Length: #{body.bytesize}\r\n\r\n#{body}"
      RSIP::Message::Framing.validate_framing(msg).should == true
    end

    it "raises SIPParserError when Content-Length does not match body bytesize" do
      msg = "INVITE sip:user@example.com SIP/2.0\r\nContent-Length: 100\r\n\r\nshortbody"
      lambda {
        RSIP::Message::Framing.validate_framing(msg)
      }.should raise_error(RSIP::SIPParserError, /Content-Length declares 100 but body is 9 bytes/)
    end

    it "returns true when no Content-Length header is present, regardless of body" do
      msg = "INVITE sip:user@example.com SIP/2.0\r\nVia: SIP/2.0/UDP 10.0.0.1\r\n\r\nsome body data"
      RSIP::Message::Framing.validate_framing(msg).should == true
    end

    it "validates INVITE fixture from blueprints" do
      RSIP::Message::Framing.validate_framing(INVITE).should == true
    end

    # INVITE_WITH_COMPACT_HEADERS fixture has a real-world Content-Length mismatch
    # (compact header 'l: 265' vs actual body), so validate_framing correctly raises
    it "raises SIPParserError for INVITE_WITH_COMPACT_HEADERS fixture with Content-Length mismatch" do
      lambda {
        RSIP::Message::Framing.validate_framing(INVITE_WITH_COMPACT_HEADERS)
      }.should raise_error(RSIP::SIPParserError, /Content-Length/)
    end

    it "validates Content-Length using compact header form 'l' (RFC 3261 Section 20.14)" do
      body = "v=0\r\n"
      msg = "INVITE sip:user@example.com SIP/2.0\r\nl: #{body.bytesize}\r\n\r\n#{body}"
      RSIP::Message::Framing.validate_framing(msg).should == true
    end

    it "raises SIPParserError when compact Content-Length 'l' does not match body bytesize" do
      msg = "INVITE sip:user@example.com SIP/2.0\r\nl: 100\r\n\r\nshortbody"
      lambda {
        RSIP::Message::Framing.validate_framing(msg)
      }.should raise_error(RSIP::SIPParserError, /Content-Length declares 100/)
    end

    it "returns true for Content-Length: 0 with empty body" do
      msg = "INVITE sip:user@example.com SIP/2.0\r\nContent-Length: 0\r\n\r\n"
      RSIP::Message::Framing.validate_framing(msg).should == true
    end

    it "raises SIPParserError for Content-Length: 0 with non-empty body" do
      msg = "INVITE sip:user@example.com SIP/2.0\r\nContent-Length: 0\r\n\r\ntrailing"
      lambda {
        RSIP::Message::Framing.validate_framing(msg)
      }.should raise_error(RSIP::SIPParserError, /Content-Length declares 0/)
    end
  end
end
