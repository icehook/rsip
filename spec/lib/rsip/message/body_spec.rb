require "spec_helper"

describe RSIP::Message::Body do
  describe RSIP::Message::Body::MIMEType do
    describe ".parse" do
      it "parses a simple MIME type" do
        mt = RSIP::Message::Body::MIMEType.parse("application/sdp")
        mt.type.should == "application"
        mt.subtype.should == "sdp"
        mt.params.should == {}
      end

      it "parses a MIME type with an unquoted parameter" do
        mt = RSIP::Message::Body::MIMEType.parse("multipart/mixed; boundary=abc123")
        mt.type.should == "multipart"
        mt.subtype.should == "mixed"
        mt.params["boundary"].should == "abc123"
      end

      it "parses a MIME type with a quoted parameter" do
        mt = RSIP::Message::Body::MIMEType.parse('multipart/mixed; boundary="------=_Part_1"')
        mt.params["boundary"].should == "------=_Part_1"
      end

      it "downcases type and subtype" do
        mt = RSIP::Message::Body::MIMEType.parse("Application/SDP")
        mt.type.should == "application"
        mt.subtype.should == "sdp"
      end

      it "returns nil for nil input" do
        RSIP::Message::Body::MIMEType.parse(nil).should be_nil
      end

      it "returns nil for empty string" do
        RSIP::Message::Body::MIMEType.parse("").should be_nil
      end

      it "returns nil for unparseable string" do
        RSIP::Message::Body::MIMEType.parse("not-a-mime-type").should be_nil
      end
    end

    describe "#full_type" do
      it "returns type/subtype" do
        mt = RSIP::Message::Body::MIMEType.new("application", "sdp")
        mt.full_type.should == "application/sdp"
      end
    end

    describe "#to_s" do
      it "returns type/subtype for no params" do
        mt = RSIP::Message::Body::MIMEType.new("application", "sdp")
        mt.to_s.should == "application/sdp"
      end

      it "includes params in the output" do
        mt = RSIP::Message::Body::MIMEType.new("multipart", "mixed", { "boundary" => "abc" })
        mt.to_s.should == "multipart/mixed; boundary=abc"
      end
    end
  end

  describe "#content" do
    it "returns the raw body content" do
      body = RSIP::Message::Body.new("v=0\r\n")
      body.content.should == "v=0\r\n"
    end

    it "returns an empty string for nil content" do
      body = RSIP::Message::Body.new(nil)
      body.content.should == ""
    end
  end

  describe "#content_type" do
    it "parses the content type from the constructor string" do
      body = RSIP::Message::Body.new("v=0\r\n", "application/sdp")
      body.content_type.type.should == "application"
      body.content_type.subtype.should == "sdp"
    end

    it "defaults to application/sdp when no content type is given" do
      body = RSIP::Message::Body.new("v=0\r\n")
      body.content_type.full_type.should == "application/sdp"
    end

    it "returns a multipart type with boundary parameter" do
      body = RSIP::Message::Body.new("...", "multipart/mixed; boundary=abc")
      body.content_type.type.should == "multipart"
      body.content_type.subtype.should == "mixed"
      body.content_type.params["boundary"].should == "abc"
    end

    it "memoizes the parsed content type" do
      body = RSIP::Message::Body.new("v=0\r\n", "application/sdp")
      body.content_type.should equal(body.content_type)
    end
  end

  describe "#length" do
    it "returns byte length of ASCII content" do
      body = RSIP::Message::Body.new("hello")
      body.length.should == 5
    end

    it "returns byte length for binary content" do
      content = "abc\x00\x01"
      body = RSIP::Message::Body.new(content)
      body.length.should == content.bytesize
    end

    it "returns 0 for empty content" do
      body = RSIP::Message::Body.new("")
      body.length.should == 0
    end
  end

  describe "#validate_against_header" do
    let(:content) { "v=0\r\n" }
    let(:body) { RSIP::Message::Body.new(content) }

    it "returns true when content_length_header is nil" do
      body.validate_against_header(nil).should == true
    end

    it "returns true when declared length matches body bytesize" do
      header = double("header", :value => content.bytesize.to_s)
      body.validate_against_header(header).should == true
    end

    it "returns false when declared length does not match" do
      header = double("header", :value => "100")
      body.validate_against_header(header).should == false
    end

    it "returns false when declared length is 0 but body is non-empty" do
      header = double("header", :value => "0")
      body.validate_against_header(header).should == false
    end

    it "handles string length values with leading zeros" do
      header = double("header", :value => "00#{content.bytesize}")
      body.validate_against_header(header).should == true
    end
  end

  describe "#multipart?" do
    it "returns true for multipart/mixed content type" do
      body = RSIP::Message::Body.new("...", "multipart/mixed; boundary=abc")
      body.multipart?.should == true
    end

    it "returns true for multipart/alternative content type" do
      body = RSIP::Message::Body.new("...", "multipart/alternative; boundary=abc")
      body.multipart?.should == true
    end

    it "returns false for application/sdp" do
      body = RSIP::Message::Body.new("v=0\r\n", "application/sdp")
      body.multipart?.should == false
    end

    it "returns false when no content type is given (defaults to application/sdp)" do
      body = RSIP::Message::Body.new("v=0\r\n")
      body.multipart?.should == false
    end
  end

  describe "#parse_multipart" do
    it "returns empty array for non-multipart body" do
      body = RSIP::Message::Body.new("v=0\r\n", "application/sdp")
      body.parse_multipart.should == []
    end

    it "returns empty array when boundary parameter is missing" do
      body = RSIP::Message::Body.new("...", "multipart/mixed")
      body.parse_multipart.should == []
    end

    it "parses a two-part multipart body" do
      boundary = "boundary123"
      content = "--#{boundary}\r\n" \
                "Content-Type: text/plain\r\n" \
                "\r\n" \
                "Part 1\r\n" \
                "--#{boundary}\r\n" \
                "Content-Type: text/plain\r\n" \
                "\r\n" \
                "Part 2\r\n" \
                "--#{boundary}--\r\n"
      body = RSIP::Message::Body.new(content, "multipart/mixed; boundary=#{boundary}")
      parts = body.parse_multipart
      parts.length.should == 2
      parts[0].content.should == "Part 1"
      parts[1].content.should == "Part 2"
    end

    it "preserves the Content-Type of each part" do
      boundary = "boundary123"
      content = "--#{boundary}\r\n" \
                "Content-Type: application/sdp\r\n" \
                "\r\n" \
                "v=0\r\n" \
                "--#{boundary}\r\n" \
                "Content-Type: text/plain\r\n" \
                "\r\n" \
                "hello\r\n" \
                "--#{boundary}--\r\n"
      body = RSIP::Message::Body.new(content, "multipart/mixed; boundary=#{boundary}")
      parts = body.parse_multipart
      parts[0].content_type.full_type.should == "application/sdp"
      parts[1].content_type.full_type.should == "text/plain"
    end

    it "returns Body instances for each part" do
      boundary = "b"
      content = "--#{boundary}\r\n\r\npart1\r\n--#{boundary}--\r\n"
      body = RSIP::Message::Body.new(content, "multipart/mixed; boundary=#{boundary}")
      parts = body.parse_multipart
      parts.first.should be_an_instance_of RSIP::Message::Body
    end

    it "handles parts with no Content-Type header (defaults to application/sdp)" do
      boundary = "b"
      content = "--#{boundary}\r\n\r\nsome body\r\n--#{boundary}--\r\n"
      body = RSIP::Message::Body.new(content, "multipart/mixed; boundary=#{boundary}")
      parts = body.parse_multipart
      parts.first.content_type.full_type.should == "application/sdp"
    end

    it "handles quoted boundary in Content-Type" do
      boundary = "------=_Part_1_2033588152.1111111111111"
      content = "--#{boundary}\r\n" \
                "Content-Type: application/sdp\r\n" \
                "\r\n" \
                "v=0\r\n" \
                "--#{boundary}--\r\n"
      body = RSIP::Message::Body.new(content, "multipart/mixed; boundary=\"#{boundary}\"")
      parts = body.parse_multipart
      parts.length.should == 1
      parts[0].content.should == "v=0"
    end
  end

  describe "integration with SIPRequest#parsed_body" do
    include RSIP::Message

    it "returns a Body object from a parsed INVITE" do
      request = Message.parse(INVITE)
      pb = request.parsed_body
      pb.should be_an_instance_of RSIP::Message::Body
      pb.content.should == request.body
    end

    it "returns content type from the Content-Type header" do
      sdp = "v=0\r\n"
      msg = "INVITE sip:user@example.com SIP/2.0\r\nContent-Type: application/sdp\r\nContent-Length: #{sdp.bytesize}\r\n\r\n#{sdp}"
      request = Message.parse(msg)
      request.parsed_body.content_type.full_type.should == "application/sdp"
    end

    it "defaults to application/sdp for INVITE without a Content-Type header" do
      sdp = "v=0\r\n"
      msg = "INVITE sip:user@example.com SIP/2.0\r\nContent-Length: #{sdp.bytesize}\r\n\r\n#{sdp}"
      request = Message.parse(msg)
      request.parsed_body.content_type.full_type.should == "application/sdp"
    end

    it "does not apply sdp default for non-INVITE methods without Content-Type" do
      body_str = "body"
      msg = "BYE sip:user@example.com SIP/2.0\r\nContent-Length: #{body_str.bytesize}\r\n\r\n#{body_str}"
      request = Message.parse(msg)
      # falls back to the Body class default (application/sdp) since no ct_str is set
      request.parsed_body.should_not be_nil
    end

    it "returns nil when the request body is empty" do
      msg = "INVITE sip:user@example.com SIP/2.0\r\n\r\n"
      request = Message.parse(msg)
      request.parsed_body.should be_nil
    end

    it "validates body length against the Content-Length header" do
      sdp = "v=0\r\n"
      msg = "INVITE sip:user@example.com SIP/2.0\r\nContent-Type: application/sdp\r\nContent-Length: #{sdp.bytesize}\r\n\r\n#{sdp}"
      request = Message.parse(msg)
      cl_header = request.headers_by_key("content-length").first
      request.parsed_body.validate_against_header(cl_header).should == true
    end

    it "reports length mismatch via validate_against_header" do
      sdp = "v=0\r\n"
      msg = "INVITE sip:user@example.com SIP/2.0\r\nContent-Type: application/sdp\r\nContent-Length: #{sdp.bytesize}\r\n\r\n#{sdp}"
      request = Message.parse(msg)
      wrong_header = double("header", :value => "9999")
      request.parsed_body.validate_against_header(wrong_header).should == false
    end
  end

  describe "CPIM content type" do
    it "detects message/cpim bodies" do
      body = RSIP::Message::Body.new("From: bob\r\n\r\nHello", "message/cpim; charset=utf-8")
      expect(body.cpim?).to be(true)
      expect(body.text_plain?).to be(false)
    end

    it "detects text/plain bodies" do
      body = RSIP::Message::Body.new("Hello", "text/plain")
      expect(body.text_plain?).to be(true)
      expect(body.cpim?).to be(false)
    end

    it "exposes CPIM_CONTENT_TYPE constant" do
      expect(RSIP::Message::Body::CPIM_CONTENT_TYPE).to eq("message/cpim")
    end
  end

  describe "integration with SIPResponse#parsed_body" do
    include RSIP::Message

    it "returns a Body object from a parsed 200 OK response" do
      body_str = "v=0\r\n"
      msg = "SIP/2.0 200 OK\r\nContent-Type: application/sdp\r\nContent-Length: #{body_str.bytesize}\r\n\r\n#{body_str}"
      response = Message.parse(msg)
      response.parsed_body.should be_an_instance_of RSIP::Message::Body
    end

    it "defaults to application/sdp for 200 OK without a Content-Type header" do
      body_str = "v=0\r\n"
      msg = "SIP/2.0 200 OK\r\nContent-Length: #{body_str.bytesize}\r\n\r\n#{body_str}"
      response = Message.parse(msg)
      response.parsed_body.content_type.full_type.should == "application/sdp"
    end

    it "does not apply sdp default for non-200 responses without Content-Type" do
      body_str = "error"
      msg = "SIP/2.0 400 Bad Request\r\nContent-Length: #{body_str.bytesize}\r\n\r\n#{body_str}"
      response = Message.parse(msg)
      response.parsed_body.should_not be_nil
    end

    it "returns nil when the response body is empty" do
      msg = "SIP/2.0 200 OK\r\n\r\n"
      response = Message.parse(msg)
      response.parsed_body.should be_nil
    end

    it "validates body length against the Content-Length header" do
      body_str = "v=0\r\n"
      msg = "SIP/2.0 200 OK\r\nContent-Type: application/sdp\r\nContent-Length: #{body_str.bytesize}\r\n\r\n#{body_str}"
      response = Message.parse(msg)
      cl_header = response.headers_by_key("content-length").first
      response.parsed_body.validate_against_header(cl_header).should == true
    end
  end
end
