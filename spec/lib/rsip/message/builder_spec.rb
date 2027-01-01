require "spec_helper"

include RSIP::Message

describe "SIP Message Builder and Parser Extensions" do
  # ===== SIPRequest.build =====
  describe "SIPRequest.build" do
    it "builds a SIPRequest from method, uri string, and version" do
      req = SIPRequest.build("INVITE", "sip:user@example.com")
      req.should be_an_instance_of SIPRequest
      req.method.should == "INVITE"
    end

    it "builds a SIPRequest with a SIPURI object as the URI" do
      uri = Parser.parse_uri("sip:alice@atlanta.com")
      req = SIPRequest.build("BYE", uri)
      req.should be_an_instance_of SIPRequest
      req.request_uri.host.should == "atlanta.com"
    end

    it "builds a SIPRequest with headers" do
      to_header = Header::ToHeader.new("To", "<sip:user@example.com>")
      from_header = Header::FromHeader.new("From", "<sip:caller@example.com>;tag=abc")
      req = SIPRequest.build("INVITE", "sip:user@example.com", "2.0", [to_header, from_header])
      req.should be_an_instance_of SIPRequest
      req.headers_by_key("to").length.should == 1
      req.headers_by_key("from").length.should == 1
    end

    it "builds a SIPRequest with a body" do
      body = "v=0\r\no=user 1 1 IN IP4 127.0.0.1\r\n"
      req = SIPRequest.build("INVITE", "sip:user@example.com", "2.0", [], body)
      req.should be_an_instance_of SIPRequest
      req.body.should == body
    end

    it "stores and serializes one authoritative byte count for a non-ASCII body" do
      body = "caf\u00e9\r\n"
      compact = Header::GenericHeader.new("L", "1")
      canonical = Header::ContentLengthHeader.new("X-Length", "2")
      standard = Header::GenericHeader.new("CONTENT-LENGTH", "3")
      headers = [compact, canonical, standard]

      req = SIPRequest.build("MESSAGE", "sip:user@example.com", "2.0", headers, body)
      reparsed = Message.parse(req.serialize, :strict => true)

      req.headers.map(&:serialize).should == ["L: #{body.bytesize}"]
      req.headers_by_key("content-length").map(&:value).should == [body.bytesize.to_s]
      reparsed.headers.map(&:serialize).should == ["L: #{body.bytesize}"]
      reparsed.body.should == body
      headers.map(&:value).should == %w[1 2 3]
    end

    it "inserts one zero Content-Length when no body or length is supplied" do
      req = SIPRequest.build("OPTIONS", "sip:example.com")

      req.headers_by_key("content-length").map(&:value).should == ["0"]
      req.serialize.should == "OPTIONS sip:example.com SIP/2.0\r\nContent-Length: 0\r\n\r\n"
    end

    it "produces serialized data that can be re-parsed" do
      to_header = Header::ToHeader.new("To", "<sip:user@example.com>")
      req = SIPRequest.build("REGISTER", "sip:example.com", "2.0", [to_header])
      reparsed = Message.parse(req.serialize)
      reparsed.should be_an_instance_of SIPRequest
      reparsed.method.should == "REGISTER"
    end

    it "uses the default version 2.0 when version is omitted" do
      req = SIPRequest.build("OPTIONS", "sip:example.com")
      req.serialize.should include("SIP/2.0")
    end
  end

  # ===== SIPRequest#body =====
  describe "SIPRequest#body" do
    it "returns the message body from a parsed INVITE" do
      req = Message.parse(INVITE)
      b = req.body
      b.should_not be_nil
      b.should include("v=0")
    end

    it "returns nil or empty string when no body is present" do
      msg = "INVITE sip:user@example.com SIP/2.0\r\nTo: <sip:user@example.com>\r\n\r\n"
      req = Message.parse(msg)
      result = req.body
      (result.nil? || result.empty?).should be true
    end
  end

  # ===== SIPRequest#serialize and #to_s =====
  describe "SIPRequest#serialize and #to_s" do
    it "returns the raw SIP message string from serialize" do
      req = Message.parse(INVITE)
      s = req.serialize
      s.should be_a String
      s.should include("INVITE")
      s.should include("SIP/2.0")
    end

    it "returns the raw SIP message string from to_s" do
      req = Message.parse(INVITE)
      req.to_s.should == req.serialize
    end

    it "preserves headers and body in serialized output" do
      req = Message.parse(INVITE)
      s = req.serialize
      s.should include("Call-ID:")
      s.should include("v=0")
    end
  end

  # ===== SIPResponse#body =====
  describe "SIPResponse#body" do
    it "returns nil or empty string when response has no body" do
      resp = Message.parse(REDIRECT)
      result = resp.body
      (result.nil? || result.empty?).should be true
    end

    it "returns body when response has one" do
      body = "v=0\r\no=server 1 1 IN IP4 192.0.2.1\r\n"
      raw = "SIP/2.0 200 OK\r\nContent-Length: #{body.bytesize}\r\n\r\n#{body}"
      resp = Message.parse(raw)
      resp.body.should == body
    end
  end

  # ===== SIPResponse#serialize and #to_s =====
  describe "SIPResponse#serialize and #to_s" do
    it "returns the raw SIP message string from serialize" do
      resp = Message.parse(REDIRECT)
      s = resp.serialize
      s.should be_a String
      s.should include("SIP/2.0")
      s.should include("300")
    end

    it "returns the raw SIP message string from to_s" do
      resp = Message.parse(REDIRECT)
      resp.to_s.should == resp.serialize
    end

    it "serialize returns the data built by SIPResponse.build" do
      req = Message.parse(INVITE)
      resp = req.build_sip_response(200)
      s = resp.serialize
      s.should include("SIP/2.0 200 OK")
    end
  end

  # ===== SIPRequest#to_sip_string =====
  describe "SIPRequest#to_sip_string" do
    it "returns a String" do
      req = Message.parse(INVITE)
      req.to_sip_string.should be_a String
    end

    it "includes the request line" do
      req = Message.parse(INVITE)
      s = req.to_sip_string
      s.should include("INVITE")
      s.should include("SIP/2.0")
    end

    it "includes all headers" do
      req = Message.parse(INVITE)
      s = req.to_sip_string
      s.should include("Call-ID:")
      s.should include("CSeq:")
    end

    it "includes the body by default" do
      req = Message.parse(INVITE)
      s = req.to_sip_string
      s.should include("v=0")
    end

    it "omits the body when body: false is passed" do
      req = Message.parse(INVITE)
      s = req.to_sip_string(:body => false)
      s.should_not include("v=0")
    end

    it "sets Content-Length to 0 when body: false is passed" do
      req = Message.parse(INVITE)
      s = req.to_sip_string(:body => false)
      s.should match(/Content-Length:\s*0/)
    end

    it "preserves header order" do
      req = Message.parse(INVITE)
      s = req.to_sip_string
      max_fwd_pos = s.index("Max-Forwards")
      cseq_pos = s.index("CSeq")
      max_fwd_pos.should < cseq_pos
    end

    it "can be re-parsed to produce an equivalent SIPRequest" do
      req = Message.parse(INVITE)
      reparsed = Message.parse(req.to_sip_string)
      reparsed.should be_an_instance_of SIPRequest
      reparsed.method.should == req.method
      reparsed.call_id.should == req.call_id
    end

    it "serializes compact header forms correctly" do
      req = Message.parse(INVITE_WITH_COMPACT_HEADERS)
      s = req.to_sip_string
      s.should be_a String
      reparsed = Message.parse(s)
      reparsed.should be_an_instance_of SIPRequest
      reparsed.headers_by_key("via").should_not be_empty
    end

    it "works for a built request" do
      to_header = Header::ToHeader.new("To", "<sip:user@example.com>")
      req = SIPRequest.build("REGISTER", "sip:example.com", "2.0", [to_header])
      s = req.to_sip_string
      s.should include("REGISTER sip:example.com SIP/2.0")
      s.should include("To:")
    end

    it "preserves the escaped request target while keeping the decoded URI accessor" do
      target = "sip:sales%40desk@example.com;label=a%3Bb?subject=a%26b"
      raw = "OPTIONS #{target} SIP/2.0\r\nContent-Length: 0\r\n\r\n"
      req = Message.parse(raw)

      req.request_uri.full.should == "sip:sales@desk@example.com;label=a;b?subject=a&b"
      req.request_uri.user.user.should == "sales@desk"
      req.to_sip_string.should == raw
      SIPRequest.build(req.method, req.request_uri).serialize.should == raw
    end

    it "preserves lenient request targets that cannot be parsed as SIP URIs" do
      ["*", "urn:example:device%2Fname", "sip:alice%@example.com"].each do |target|
        raw = "OPTIONS #{target} SIP/2.0\r\nContent-Length: 0\r\n\r\n"
        req = Message.parse(raw)

        req.request_uri.should be_nil
        req.request_target.should == target
        req.to_sip_string.should == raw
        SIPRequest.build("OPTIONS", target).to_sip_string.should == raw
      end
    end

    it "returns the serializable request target for parsed and unparsed targets" do
      escaped = "sip:sales%40desk@example.com;label=a%3Bb"
      parsed = Message.parse("OPTIONS #{escaped} SIP/2.0\r\nContent-Length: 0\r\n\r\n")
      unparsed = Message.parse("OPTIONS * SIP/2.0\r\nContent-Length: 0\r\n\r\n")

      parsed.request_target.should == escaped
      unparsed.request_target.should == "*"
      SIPRequest.build("OPTIONS", parsed.request_target).to_sip_string.should == parsed.to_sip_string
      SIPRequest.build("OPTIONS", unparsed.request_target).to_sip_string.should == unparsed.to_sip_string
    end

    it "raises SIPParserError in strict mode for a malformed escape" do
      raw = "OPTIONS sip:alice%@example.com SIP/2.0\r\nContent-Length: 0\r\n\r\n"

      lambda { Message.parse(raw, :strict => true) }.should raise_error(RSIP::SIPParserError)
    end

    it "replaces stale length aliases in rebuilt output without mutating the source" do
      body = [0x00, 0xFF, 0x0D, 0x0A, 0x0D, 0x0A, 0x61, 0x62, 0x63].pack("C*")
      raw = "MESSAGE sip:user@example.com SIP/2.0\r\n\r\n".b + body
      heading = Parser.parse_request_line("MESSAGE sip:user@example.com SIP/2.0")
      headers = [Header::GenericHeader.new("Content-Length", "1"), Header::GenericHeader.new("l", "2")]
      req = SIPRequest.new(raw, heading, headers)

      rebuilt = Message.parse(req.to_sip_string, :strict => true)
      rebuilt.body.should == body
      rebuilt.headers.map(&:serialize).should == ["Content-Length: #{body.bytesize}"]

      omitted = Message.parse(req.to_sip_string(:body => false), :strict => true)
      omitted.body.to_s.should be_empty
      omitted.headers.map(&:serialize).should == ["Content-Length: 0"]
      req.headers.map(&:value).should == %w[1 2]
    end

    it "inserts Content-Length when rebuilding a request that did not declare it" do
      req = Message.parse("MESSAGE sip:user@example.com SIP/2.0\r\n\r\nhello")
      rebuilt = Message.parse(req.to_sip_string, :strict => true)

      rebuilt.headers_by_key("content-length").map(&:value).should == ["5"]
      rebuilt.body.should == "hello"
    end

    it "round-trips a message with a body" do
      req = Message.parse(INVITE)
      s = req.to_sip_string
      reparsed = Message.parse(s)
      reparsed.body.should == req.body
    end
  end

  # ===== SIPResponse#to_sip_string =====
  describe "SIPResponse#to_sip_string" do
    it "returns a String" do
      resp = Message.parse(REDIRECT)
      resp.to_sip_string.should be_a String
    end

    it "includes the response line" do
      resp = Message.parse(REDIRECT)
      s = resp.to_sip_string
      s.should include("SIP/2.0")
      s.should include("300")
    end

    it "includes all headers" do
      resp = Message.parse(REDIRECT)
      s = resp.to_sip_string
      s.should include("Call-ID:")
      s.should include("CSeq:")
    end

    it "can be re-parsed to produce an equivalent SIPResponse" do
      resp = Message.parse(REDIRECT)
      reparsed = Message.parse(resp.to_sip_string)
      reparsed.should be_an_instance_of SIPResponse
      reparsed.status.should == resp.status
      reparsed.reason.should == resp.reason
    end

    it "includes the body by default when present" do
      body = "v=0\r\no=server 1 1 IN IP4 192.0.2.1\r\n"
      raw = "SIP/2.0 200 OK\r\nContent-Length: #{body.bytesize}\r\n\r\n#{body}"
      resp = Message.parse(raw)
      resp.to_sip_string.should include("v=0")
    end

    it "omits the body when body: false is passed" do
      body = "v=0\r\no=server 1 1 IN IP4 192.0.2.1\r\n"
      raw = "SIP/2.0 200 OK\r\nContent-Length: #{body.bytesize}\r\n\r\n#{body}"
      resp = Message.parse(raw)
      resp.to_sip_string(:body => false).should_not include("v=0")
    end

    it "sets Content-Length to 0 when body: false is passed" do
      body = "v=0\r\no=server 1 1 IN IP4 192.0.2.1\r\n"
      raw = "SIP/2.0 200 OK\r\nContent-Length: #{body.bytesize}\r\n\r\n#{body}"
      resp = Message.parse(raw)
      resp.to_sip_string(:body => false).should match(/Content-Length:\s*0/)
    end

    it "works for a built response" do
      req = Message.parse(INVITE)
      resp = req.build_sip_response(200)
      s = resp.to_sip_string
      s.should include("SIP/2.0 200 OK")
    end

    it "preserves header order" do
      resp = Message.parse(REDIRECT)
      s = resp.to_sip_string
      to_pos = s.index("To:")
      from_pos = s.index("From:")
      to_pos.should < from_pos
    end
  end

  # ===== SIPResponse#sip_uris_by_key =====
  describe "SIPResponse#sip_uris_by_key" do
    it "returns an array of SIPURIs from the Contact header of a redirect response" do
      uris = Message.parse(REDIRECT).sip_uris_by_key("contact")
      uris.should be_an_instance_of Array
      uris.first.should be_an_instance_of SIPURI
    end

    it "returns an array of SIPURIs from the To header" do
      uris = Message.parse(REDIRECT).sip_uris_by_key("to")
      uris.should_not be_empty
      uris.first.should be_an_instance_of SIPURI
    end

    it "returns an empty array for a key with no headers" do
      resp = Message.parse(REDIRECT)
      resp.sip_uris_by_key("record-route").should == []
    end
  end
end
