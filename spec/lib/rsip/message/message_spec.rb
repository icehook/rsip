require "spec_helper"

include RSIP::Message

describe RSIP::Message do
  it "should throw SIPError when message type not found" do
    -> { Message.parse("testing") }.should raise_error(SIPError)
  end

  it "should parse an INVITE and return a SIPRequest instance" do
    Message.parse(INVITE).should be_an_instance_of SIPRequest
  end

  it "should parse a REDIRECT and return a SIPResponse instance" do
    Message.parse(REDIRECT).should be_an_instance_of SIPResponse
  end

  it "should parse a INVITE_WITH_COMPACT_HEADERS and return a SIPRequest instance" do
    Message.parse(INVITE_WITH_COMPACT_HEADERS).should be_an_instance_of SIPRequest
  end

  it "should parse a INVITE_WITH_COMPACT_HEADERS and set headers to format=compact" do
    sr = Message.parse(INVITE_WITH_COMPACT_HEADERS)
    to_header = sr.headers_by_key("to")[0]
    to_header.serialize[0].should == "t"
  end

  it "parses request contract: method and request_uri from INVITE" do
    request = Message.parse(INVITE)

    request.should be_an_instance_of SIPRequest
    request.method.should == "INVITE"
    request.request_uri.should be_an_instance_of SIPURI
  end

  it "parses response contract: status_code and reason from REDIRECT" do
    response = Message.parse(REDIRECT)

    response.should be_an_instance_of SIPResponse
    response.status_code.should == 300
    response.reason.should == "Redirect"
  end

  it "preserves CRLF framing between header and body sections" do
    INVITE.should include("\r\n\r\n")
    lambda { Message.parse(INVITE) }.should_not raise_error
  end

  it "maps compact headers to canonical keys for lookup" do
    request = Message.parse(INVITE_WITH_COMPACT_HEADERS)

    request.headers_by_key("to").should_not be_empty
    request.headers_by_key("from").should_not be_empty
    request.headers_by_key("via").should_not be_empty
    request.headers_by_key("contact").should_not be_empty
    request.headers_by_key("call-id").should_not be_empty
    request.headers_by_key("content-type").should_not be_empty
    request.headers_by_key("content-length").should_not be_empty
  end

  it "supports strict mode at top-level parse" do
    Message.parse(INVITE, :strict => true).should be_an_instance_of SIPRequest
  end

  it "rejects unknown method in strict mode" do
    lambda { Message.parse("FOOBAR sip:user@example.com SIP/2.0\r\n\r\n", :strict => true) }.should raise_error(SIPError)
  end

  it "rejects invalid response status in strict mode" do
    lambda { Message.parse("SIP/2.0 799 NotAStatus\r\n\r\n", :strict => true) }.should raise_error(SIPError)
  end

  it "enforces Content-Length in strict mode" do
    payload = "v=0\r\n"
    msg = "INVITE sip:user@example.com SIP/2.0\r\nContent-Length: #{payload.bytesize}\r\n\r\n#{payload}"

    Message.parse(msg, :strict => true).should be_an_instance_of SIPRequest
  end

  it "rejects Content-Length mismatch in strict mode" do
    msg = "INVITE sip:user@example.com SIP/2.0\r\nContent-Length: 100\r\n\r\nshortbody"

    lambda { Message.parse(msg, :strict => true) }.should raise_error(SIPError)
  end

  # RFC 3261 Section 7.4.2: two disagreeing declarations name no body length, so a
  # strict parse refuses the message even though the first spelling matches the body.
  # Validating against the first header alone would accept this request.
  it "rejects conflicting Content-Length spellings in strict mode" do
    msg = "INVITE sip:user@example.com SIP/2.0\r\nContent-Length: 3\r\nl: 9\r\n\r\nabc"

    lambda { Message.parse(msg, :strict => true) }.should raise_error(SIPError)
    Message.parse(msg).body.should == "abc"
  end

  it "rejects CSeq method mismatch in strict mode" do
    msg = "INVITE sip:user@example.com SIP/2.0\r\nCSeq: 1 BYE\r\nContent-Length: 0\r\n\r\n"

    lambda { Message.parse(msg, :strict => true) }.should raise_error(SIPError)
  end

  # ===== Content-Length Framing & Body Handling =====
  describe "Content-Length framing and body extraction" do
    it "should extract body correctly when Content-Length matches" do
      body = "v=0\r\no=user1 53655765 2353687637 IN IP4 128.3.4.5\r\n"
      msg = "INVITE sip:user@example.com SIP/2.0\r\nContent-Length: #{body.bytesize}\r\n\r\n#{body}"

      request = Message.parse(msg)
      request.body.should == body
    end

    it "should preserve exact body bytes when Content-Length is specified" do
      body = "Test body with\r\nCRLF line endings"
      msg = "INVITE sip:user@example.com SIP/2.0\r\nContent-Length: #{body.bytesize}\r\n\r\n#{body}"

      request = Message.parse(msg)
      request.body.should == body
    end

    it "should handle zero Content-Length (no body)" do
      msg = "INVITE sip:user@example.com SIP/2.0\r\nContent-Length: 0\r\n\r\n"

      request = Message.parse(msg)
      request.body.should be_empty
    end

    it "should handle missing Content-Length with no body" do
      msg = "INVITE sip:user@example.com SIP/2.0\r\nVia: SIP/2.0/UDP 10.0.0.1\r\n\r\n"

      request = Message.parse(msg)
      request.body.should be_empty
    end

    it "should reject Content-Length mismatch with less body than stated in strict mode" do
      msg = "INVITE sip:user@example.com SIP/2.0\r\nContent-Length: 100\r\n\r\nshortbody"

      lambda { Message.parse(msg, :strict => true) }.should raise_error(SIPError)
    end

    it "should accept Content-Length mismatch in lenient mode (body returned as-is)" do
      msg = "INVITE sip:user@example.com SIP/2.0\r\nContent-Length: 4\r\n\r\nlongerbody"

      request = Message.parse(msg, :strict => false)
      # In lenient mode body is returned as-is (no truncation to Content-Length)
      request.body.should == "longerbody"
    end

    it "should handle Content-Length: 0 with trailing data" do
      msg = "INVITE sip:user@example.com SIP/2.0\r\nContent-Length: 0\r\n\r\ntrailing data"

      request = Message.parse(msg)
      # Body is available as raw string even when Content-Length: 0
      request.body.should == "trailing data"
    end

    it "should parse body with binary/non-UTF8 data when Content-Length is correct" do
      binary_body = "binary\x00\x01\x02"
      msg = "INVITE sip:user@example.com SIP/2.0\r\nContent-Length: #{binary_body.bytesize}\r\n\r\n#{binary_body}"

      request = Message.parse(msg)
      request.body.should_not be_nil
    end

    it "should split message at CRLF CRLF boundary correctly" do
      body = "body content"
      msg = "INVITE sip:user@example.com SIP/2.0\r\nContent-Length: #{body.bytesize}\r\n\r\n#{body}"

      request = Message.parse(msg)
      request.body.should == body
    end

    it "should handle message with multiple header lines before body" do
      body = "test"
      msg = "INVITE sip:user@example.com SIP/2.0\r\nVia: SIP/2.0/UDP 10.0.0.1\r\nFrom: <sip:user@example.com>\r\nContent-Length: #{body.bytesize}\r\n\r\n#{body}"

      request = Message.parse(msg)
      request.body.should == body
    end

    it "should extract Content-Length header value correctly" do
      body = "test"
      msg = "INVITE sip:user@example.com SIP/2.0\r\nContent-Length: #{body.bytesize}\r\n\r\n#{body}"

      request = Message.parse(msg)
      content_length_header = request.headers_by_key("content-length").first
      # ContentLengthHeader is a GenericHeader-based class, value is the raw string
      content_length_header.value.should == body.bytesize.to_s
    end

    it "should handle Content-Length with leading zeros" do
      body = "x"
      msg = "INVITE sip:user@example.com SIP/2.0\r\nContent-Length: 001\r\n\r\n#{body}"

      request = Message.parse(msg)
      request.body.should == body
    end

    it "should handle body that contains CRLF sequences" do
      body = "line1\r\nline2\r\nline3"
      msg = "INVITE sip:user@example.com SIP/2.0\r\nContent-Length: #{body.bytesize}\r\n\r\n#{body}"

      request = Message.parse(msg)
      request.body.should == body
    end

    it "should handle body with single LF (non-compliant but tolerated)" do
      body = "line1\nline2"
      msg = "INVITE sip:user@example.com SIP/2.0\r\nContent-Length: #{body.bytesize}\r\n\r\n#{body}"

      request = Message.parse(msg)
      request.body.should == body
    end

    it "should preserve whitespace in body exactly" do
      body = "  leading and trailing  "
      msg = "INVITE sip:user@example.com SIP/2.0\r\nContent-Length: #{body.bytesize}\r\n\r\n#{body}"

      request = Message.parse(msg)
      request.body.should == body
    end

    it "should handle large Content-Length value" do
      body = "x" * 10000
      msg = "INVITE sip:user@example.com SIP/2.0\r\nContent-Length: #{body.bytesize}\r\n\r\n#{body}"

      request = Message.parse(msg)
      request.body.should == body
    end

    it "should enforce Content-Length in strict mode when mismatch with extra body" do
      body = "short"
      msg = "INVITE sip:user@example.com SIP/2.0\r\nContent-Length: 3\r\n\r\n#{body}"

      lambda { Message.parse(msg, :strict => true) }.should raise_error(SIPError)
    end

    it "should enforce Content-Length in strict mode when less body provided" do
      msg = "INVITE sip:user@example.com SIP/2.0\r\nContent-Length: 100\r\n\r\nshortbody"

      lambda { Message.parse(msg, :strict => true) }.should raise_error(SIPError)
    end

    it "should handle response message body the same way as request" do
      body = "test body"
      msg = "SIP/2.0 200 OK\r\nContent-Length: #{body.bytesize}\r\n\r\n#{body}"

      response = Message.parse(msg)
      response.body.should == body
    end

    it "should not split on CRLF CRLF if it appears within body bounds" do
      # Simulate body that contains CRLF CRLF
      body_with_crlf_crlf = "part1\r\n\r\npart2"
      msg = "INVITE sip:user@example.com SIP/2.0\r\nContent-Length: #{body_with_crlf_crlf.bytesize}\r\n\r\n#{body_with_crlf_crlf}"

      request = Message.parse(msg)
      request.body.should == body_with_crlf_crlf
    end
  end

  it "RFCABNFError is a subclass of SIPParserError" do
    RFCABNFError.ancestors.should include(SIPParserError)
  end

  it "grammar validation: parses a valid INVITE with :validate_grammar => true without raising" do
    lambda { Message.parse(INVITE, :validate_grammar => true) }.should_not raise_error
    Message.parse(INVITE, :validate_grammar => true).should be_an_instance_of SIPRequest
  end

  it "grammar validation: does not raise in lenient mode even when SIP version is non-standard" do
    msg = "INVITE sip:user@example.com SIP/3.0\r\n" \
          "Via: SIP/2.0/UDP 192.168.1.1\r\n" \
          "To: <sip:user@example.com>\r\n" \
          "From: <sip:caller@192.168.1.1>\r\n" \
          "Call-ID: test@example.com\r\n" \
          "CSeq: 1 INVITE\r\n\r\n"

    lambda { Message.parse(msg, :validate_grammar => true) }.should_not raise_error
  end

  it "grammar validation: does not raise in lenient mode when required header is missing" do
    msg = "INVITE sip:user@example.com SIP/2.0\r\n" \
          "Via: SIP/2.0/UDP 192.168.1.1\r\n" \
          "To: <sip:user@example.com>\r\n" \
          "From: <sip:caller@192.168.1.1>\r\n" \
          "Call-ID: test@example.com\r\n\r\n"

    lambda { Message.parse(msg, :validate_grammar => true) }.should_not raise_error
  end

  it "grammar validation: raises RFCABNFError in strict mode when SIP version is not 2.0" do
    msg = "INVITE sip:user@example.com SIP/3.0\r\n" \
          "Via: SIP/2.0/UDP 192.168.1.1\r\n" \
          "To: <sip:user@example.com>\r\n" \
          "From: <sip:caller@192.168.1.1>\r\n" \
          "Call-ID: test@example.com\r\n" \
          "CSeq: 1 INVITE\r\n\r\n"

    lambda { Message.parse(msg, :validate_grammar => true, :strict => true) }.should raise_error(RFCABNFError)
  end

  it "grammar validation: raises RFCABNFError in strict mode when a required header is missing" do
    msg = "INVITE sip:user@example.com SIP/2.0\r\n" \
          "Via: SIP/2.0/UDP 192.168.1.1\r\n" \
          "To: <sip:user@example.com>\r\n" \
          "From: <sip:caller@192.168.1.1>\r\n" \
          "Call-ID: test@example.com\r\n\r\n"

    lambda { Message.parse(msg, :validate_grammar => true, :strict => true) }.should raise_error(RFCABNFError)
  end

  it "grammar validation: parses INVITE with all required headers in strict grammar mode without raising" do
    lambda { Message.parse(INVITE, :validate_grammar => true, :strict => true) }.should_not raise_error
    Message.parse(INVITE, :validate_grammar => true, :strict => true).should be_an_instance_of SIPRequest
  end

  it "grammar validation: is skipped by default (no :validate_grammar option)" do
    msg = "INVITE sip:user@example.com SIP/2.0\r\n" \
          "Via: SIP/2.0/UDP 192.168.1.1\r\n\r\n"

    lambda { Message.parse(msg) }.should_not raise_error
  end

  # ===== RFC 3261 Section 7.3.1: Header Folding =====
  describe "RFC 3261 s.7.3.1 header folding (line folding)" do
    it "parses a folded Subject header as a single header with the joined value" do
      msg = "INVITE sip:user@example.com SIP/2.0\r\n" \
            "Via: SIP/2.0/UDP 192.168.1.1\r\n" \
            "Subject: I know you're not busy,\r\n" \
            "         but can we talk?\r\n" \
            "\r\n"

      request = Message.parse(msg)
      subject_headers = request.headers_by_key("subject")
      subject_headers.should_not be_empty
      subject_headers.first.value.should == "I know you're not busy, but can we talk?"
    end

    it "parses a folded Subject header with HTAB continuation" do
      msg = "INVITE sip:user@example.com SIP/2.0\r\n" \
            "Via: SIP/2.0/UDP 192.168.1.1\r\n" \
            "Subject: I know you're not busy,\r\n" \
            "\tbut can we talk?\r\n" \
            "\r\n"

      request = Message.parse(msg)
      subject_headers = request.headers_by_key("subject")
      subject_headers.should_not be_empty
      subject_headers.first.value.should == "I know you're not busy, but can we talk?"
    end

    it "parses a folded Via header to the correct typed class" do
      msg = "INVITE sip:user@example.com SIP/2.0\r\n" \
            "Via: SIP/2.0/UDP 192.168.1.1:5060\r\n" \
            " ;branch=z9hG4bKnashds8\r\n" \
            "\r\n"

      request = Message.parse(msg)
      via_headers = request.headers_by_key("via")
      via_headers.should_not be_empty
      via_headers.first.value.should include("SIP/2.0/UDP 192.168.1.1:5060")
      via_headers.first.value.should include("branch=z9hG4bKnashds8")
    end

    it "does not alter messages that contain no folded headers" do
      request = Message.parse(INVITE)

      request.should be_an_instance_of SIPRequest
      request.headers_by_key("via").should_not be_empty
      request.headers_by_key("to").should_not be_empty
      request.headers_by_key("from").should_not be_empty
    end

    it "handles multiple folded headers in the same message" do
      msg = "INVITE sip:user@example.com SIP/2.0\r\n" \
            "Via: SIP/2.0/UDP 192.168.1.1\r\n" \
            "Subject: I know you're not busy,\r\n" \
            "         but can we talk?\r\n" \
            "X-Custom: first part,\r\n" \
            "          second part,\r\n" \
            "          third part\r\n" \
            "\r\n"

      request = Message.parse(msg)

      subject_headers = request.headers_by_key("subject")
      subject_headers.should_not be_empty
      subject_headers.first.value.should == "I know you're not busy, but can we talk?"

      custom_headers = request.headers_by_key("x-custom")
      custom_headers.should_not be_empty
      custom_headers.first.value.should == "first part, second part, third part"
    end
  end
end
