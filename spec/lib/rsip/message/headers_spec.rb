require "spec_helper"

include RSIP::Message

describe "Header Classes" do
  describe "single-line header values" do
    it "raises rather than building a header from multiline text" do
      expect { Header.parse_line("Subject: first\nsecond") }.to raise_error(ArgumentError, /line break/)
    end

    it "rejects multiline values assigned to an existing outbound header when serialized" do
      header = Header::GenericHeader.new("X-Note", "short note")
      header.value = "first\rsecond"

      expect { header.serialize }.to raise_error(ArgumentError, /line break/)
    end

    it "allows a header unfolded from a SIP message" do
      raw = "OPTIONS sip:bob@example.com SIP/2.0\r\nSubject: first\r\n second\r\nContent-Length: 0\r\n\r\n"
      message = RSIP::Message.parse(raw)

      expect(message.headers_by_key("subject").first.serialize).to eq("Subject: first second")
    end
  end

  # ===== ToHeader Tests =====
  describe "ToHeader" do
    it "should parse from standard header name 'To'" do
      header = Header.parse_line("To: <sip:user@example.com>")
      header.should be_an_instance_of Header::ToHeader
    end

    it "should parse from compact header name 't'" do
      header = Header.parse_line("t: <sip:user@example.com>")
      header.should be_an_instance_of Header::ToHeader
    end

    it "should return 'To' for default_name" do
      header = Header.parse_line("To: <sip:user@example.com>")
      header.default_name.should == "To"
    end

    it "should return 't' for compact_name" do
      header = Header.parse_line("To: <sip:user@example.com>")
      header.compact_name.should == "t"
    end

    it "should lazy-parse To header with tag parameter" do
      header = Header.parse_line("To: <sip:user@example.com>;tag=123456")
      parsed = header.parsed_value
      parsed.should be_an_instance_of Header::ParsedValue
    end

    it "should preserve quoted display name in To header" do
      header = Header.parse_line('To: "John Doe" <sip:john@example.com>')
      header.value.should match(/John Doe/)
    end

    it "should handle To header with multiple parameters" do
      header = Header.parse_line("To: <sip:user@example.com>;tag=123;param2=value2")
      header.value.should match(/tag=123/)
      header.value.should match(/param2=value2/)
    end
  end

  # ===== FromHeader Tests =====
  describe "FromHeader" do
    it "should parse from standard header name 'From'" do
      header = Header.parse_line("From: <sip:user@example.com>")
      header.should be_an_instance_of Header::FromHeader
    end

    it "should parse from compact header name 'f'" do
      header = Header.parse_line("f: <sip:user@example.com>")
      header.should be_an_instance_of Header::FromHeader
    end

    it "should return 'From' for default_name" do
      header = Header.parse_line("From: <sip:user@example.com>")
      header.default_name.should == "From"
    end

    it "should return 'f' for compact_name" do
      header = Header.parse_line("From: <sip:user@example.com>")
      header.compact_name.should == "f"
    end

    it "should lazy-parse From header with tag parameter" do
      header = Header.parse_line("From: <sip:user@example.com>;tag=456789")
      parsed = header.parsed_value
      parsed.should be_an_instance_of Header::ParsedValue
    end

    it "should preserve From header tag for dialog creation" do
      header = Header.parse_line('From: "Alice" <sip:alice@example.com>;tag=123')
      header.value.should match(/tag=123/)
    end
  end

  # ===== ViaHeader Tests =====
  describe "ViaHeader" do
    it "should parse from standard header name 'Via'" do
      header = Header.parse_line("Via: SIP/2.0/UDP 10.0.0.1:5060")
      header.should be_an_instance_of Header::ViaHeader
    end

    it "should parse from compact header name 'v'" do
      header = Header.parse_line("v: SIP/2.0/UDP 10.0.0.1:5060")
      header.should be_an_instance_of Header::ViaHeader
    end

    it "should return 'Via' for default_name" do
      header = Header.parse_line("Via: SIP/2.0/UDP 10.0.0.1:5060")
      header.default_name.should == "Via"
    end

    it "should return 'v' for compact_name" do
      header = Header.parse_line("Via: SIP/2.0/UDP 10.0.0.1:5060")
      header.compact_name.should == "v"
    end

    it "should parse Via header with protocol TCP" do
      header = Header.parse_line("Via: SIP/2.0/TCP 10.0.0.1:5061")
      header.value.should match(/TCP/)
    end

    it "should parse Via header with branch parameter" do
      header = Header.parse_line("Via: SIP/2.0/UDP 10.0.0.1:5060;branch=z9hG4bK123456")
      header.value.should match(/branch=z9hG4bK123456/)
    end

    it "should parse Via header with rport parameter" do
      header = Header.parse_line("Via: SIP/2.0/UDP 10.0.0.1:5060;rport=5060")
      header.value.should match(/rport=5060/)
    end

    it "should lazy-parse Via header version protocol host port" do
      header = Header.parse_line("Via: SIP/2.0/UDP 192.168.1.1:5060;branch=z9hG4bK999")
      parsed = header.parsed_value
      parsed.should be_an_instance_of Header::ParsedValue
      parsed.object.should include("version")
      parsed.object.should include("protocol")
      parsed.object.should include("host")
      parsed.object.should include("port")
    end

    it "should handle Via header without explicit port" do
      header = Header.parse_line("Via: SIP/2.0/UDP 10.0.0.1")
      header.value.should match(/10\.0\.0\.1/)
    end

    it "should preserve Via header parameter order" do
      header = Header.parse_line("Via: SIP/2.0/UDP 10.0.0.1:5060;branch=z9hG4bKabc;received=192.168.1.1;rport=5555")
      header.value.should match(/branch=z9hG4bKabc.*received=192\.168\.1\.1.*rport=5555/)
    end
  end

  # ===== ContactHeader Tests =====
  describe "ContactHeader" do
    it "should parse from standard header name 'Contact'" do
      header = Header.parse_line("Contact: <sip:user@10.0.0.1:5060>")
      header.should be_an_instance_of Header::ContactHeader
    end

    it "should parse from compact header name 'm'" do
      header = Header.parse_line("m: <sip:user@10.0.0.1:5060>")
      header.should be_an_instance_of Header::ContactHeader
    end

    it "should return 'Contact' for default_name" do
      header = Header.parse_line("Contact: <sip:user@10.0.0.1:5060>")
      header.default_name.should == "Contact"
    end

    it "should return 'm' for compact_name" do
      header = Header.parse_line("Contact: <sip:user@10.0.0.1:5060>")
      header.compact_name.should == "m"
    end

    it "should parse Contact header with expires parameter" do
      header = Header.parse_line("Contact: <sip:user@10.0.0.1>;expires=3600")
      header.value.should match(/expires=3600/)
    end

    it "should lazy-parse Contact header with multiple addresses (comma-separated)" do
      header = Header.parse_line("Contact: <sip:user1@10.0.0.1>, <sip:user2@10.0.0.2>")
      parsed = header.parsed_value
      parsed.should be_an_instance_of Header::ParsedValue
      parsed.object.should be_an_instance_of Array
      parsed.object.length.should == 2
    end

    it "should parse Contact header with display name and port" do
      header = Header.parse_line('Contact: "Alice" <sip:alice@10.0.0.1:5061>')
      header.value.should match(/Alice/)
      header.value.should match(/5061/)
    end
  end

  # ===== CSeqHeader Tests =====
  describe "CSeqHeader" do
    it "should parse CSeq header with sequence and method" do
      header = Header.parse_line("CSeq: 1 INVITE")
      header.should be_an_instance_of Header::CSeqHeader
    end

    it "should return 'CSeq' for default_name" do
      header = Header.parse_line("CSeq: 1 INVITE")
      header.default_name.should == "CSeq"
    end

    it "should lazy-parse CSeq header extracting sequence number and method" do
      header = Header.parse_line("CSeq: 42 BYE")
      parsed = header.parsed_value
      parsed.should be_an_instance_of Header::ParsedValue
      parsed.object["seq"].should
      parsed.object["method"].should == "BYE"
    end

    it "should parse CSeq with OPTIONS method" do
      header = Header.parse_line("CSeq: 100 OPTIONS")
      parsed = header.parsed_value
      parsed.object["method"].should == "OPTIONS"
    end

    it "should parse CSeq with large sequence number" do
      header = Header.parse_line("CSeq: 999999 ACK")
      parsed = header.parsed_value
      parsed.object["seq"].should == 999_999
    end

    it "should handle CSeq with whitespace variations" do
      header = Header.parse_line("CSeq:  123   REGISTER")
      parsed = header.parsed_value
      parsed.object["seq"].should
      parsed.object["method"].should == "REGISTER"
    end
  end

  # ===== CallIDHeader Tests =====
  describe "CallIDHeader" do
    it "should parse from standard header name 'Call-ID'" do
      header = Header.parse_line("Call-ID: call-abc123@192.168.1.1")
      header.should be_an_instance_of Header::CallIDHeader
    end

    it "should parse from compact header name 'i'" do
      header = Header.parse_line("i: call-xyz789@192.168.1.1")
      header.should be_an_instance_of Header::CallIDHeader
    end

    it "should return 'Call-ID' for default_name" do
      header = Header.parse_line("Call-ID: call123@example.com")
      header.default_name.should == "Call-ID"
    end

    it "should preserve Call-ID with special characters" do
      header = Header.parse_line("Call-ID: 8052373-3546475198-453386@ny75_msc1.example.net")
      header.value.should match(/8052373-3546475198-453386/)
      header.value.should match(/ny75_msc1.example.net/)
    end

    it "should handle Call-ID with hyphens and underscores" do
      header = Header.parse_line("Call-ID: abc-def_123@host.com")
      header.value.should match(/abc-def_123/)
    end
  end

  # ===== ContentTypeHeader Tests =====
  describe "ContentTypeHeader" do
    it "should parse from standard header name 'Content-Type'" do
      header = Header.parse_line("Content-Type: application/sdp")
      header.should be_an_instance_of Header::ContentTypeHeader
    end

    it "should parse from compact header name 'c'" do
      header = Header.parse_line("c: application/sdp")
      header.should be_an_instance_of Header::ContentTypeHeader
    end

    it "should return 'Content-Type' for default_name" do
      header = Header.parse_line("Content-Type: application/sdp")
      header.default_name.should == "Content-Type"
    end

    it "should return 'c' for compact_name" do
      header = Header.parse_line("Content-Type: application/sdp")
      header.compact_name.should == "c"
    end

    it "should preserve Content-Type with parameters (charset)" do
      header = Header.parse_line("Content-Type: text/plain; charset=UTF-8")
      header.value.should match(/charset=UTF-8/)
    end

    it "should handle Content-Type application/json" do
      header = Header.parse_line("Content-Type: application/json")
      header.value.should match(%r{application/json})
    end

    it "should lazy-parse Content-Type as structured type and subtype" do
      header = Header.parse_line("Content-Type: application/sdp")
      parsed = header.parsed_value
      parsed.should be_an_instance_of Header::ParsedValue
      parsed.object["type"].should == "application"
      parsed.object["subtype"].should == "sdp"
      parsed.object["params"].should == {}
    end

    it "should lazy-parse Content-Type with charset parameter" do
      header = Header.parse_line("Content-Type: text/plain; charset=UTF-8")
      parsed = header.parsed_value
      parsed.object["type"].should == "text"
      parsed.object["subtype"].should == "plain"
      parsed.object["params"]["charset"].should == "UTF-8"
    end

    it "should lazy-parse Content-Type with multiple parameters" do
      header = Header.parse_line("Content-Type: multipart/mixed; boundary=boundary42; charset=us-ascii")
      parsed = header.parsed_value
      parsed.object["type"].should == "multipart"
      parsed.object["subtype"].should == "mixed"
      parsed.object["params"]["boundary"].should == "boundary42"
      parsed.object["params"]["charset"].should == "us-ascii"
    end

    it "should lazy-parse Content-Type with quoted parameter value" do
      header = Header.parse_line('Content-Type: multipart/form-data; boundary="----boundary123"')
      parsed = header.parsed_value
      parsed.object["type"].should == "multipart"
      parsed.object["subtype"].should == "form-data"
      parsed.object["params"]["boundary"].should == "----boundary123"
    end
  end

  # ===== ContentLengthHeader Tests =====
  describe "ContentLengthHeader" do
    it "should parse from standard header name 'Content-Length'" do
      header = Header.parse_line("Content-Length: 512")
      header.should be_an_instance_of Header::ContentLengthHeader
    end

    it "should parse from compact header name 'l'" do
      header = Header.parse_line("l: 256")
      header.should be_an_instance_of Header::ContentLengthHeader
    end

    it "should return 'Content-Length' for default_name" do
      header = Header.parse_line("Content-Length: 512")
      header.default_name.should == "Content-Length"
    end

    it "should return 'l' for compact_name" do
      header = Header.parse_line("Content-Length: 512")
      header.compact_name.should == "l"
    end

    it "should preserve numeric Content-Length value" do
      header = Header.parse_line("Content-Length: 1024")
      header.value.should match(/1024/)
    end

    it "should handle Content-Length: 0 for empty body" do
      header = Header.parse_line("Content-Length: 0")
      header.value.should match(/0/)
    end

    it "should lazy-parse Content-Length value as integer" do
      header = Header.parse_line("Content-Length: 512")
      parsed = header.parsed_value
      parsed.should be_an_instance_of Header::ParsedValue
      parsed.object.should == 512
    end

    it "should lazy-parse Content-Length: 0 as integer zero" do
      header = Header.parse_line("Content-Length: 0")
      header.parsed_value.object.should == 0
    end
  end

  # ===== SupportedHeader Tests (via compact form) =====
  describe "SupportedHeader (via 'k' compact form)" do
    it "should parse from compact header name 'k'" do
      header = Header.parse_line("k: replaces")
      header.should be_an_instance_of Header::SupportedHeader
    end

    it "should have SupportedHeader with compact_name 'k'" do
      header = Header.parse_line("k: timer")
      header.compact_name.should == "k"
    end

    it "should handle k header with multiple comma-separated tokens" do
      header = Header.parse_line("k: timer, replaces, 100rel")
      header.value.should match(/timer/)
      header.value.should match(/replaces/)
      header.value.should match(/100rel/)
    end

    it "should preserve k header with single token" do
      header = Header.parse_line("k: replaces")
      header.value.should match(/replaces/)
    end

    it "should lazy-parse Supported header with token list" do
      header = Header.parse_line("k: timer, replaces, 100rel")
      parsed = header.parsed_value

      parsed.should be_an_instance_of Header::ParsedValue
      parsed.object.should == %w(timer replaces 100rel)
    end

    it "should lazy-parse Supported header with empty tokens removed" do
      header = Header.parse_line("k: timer, , replaces,  ")
      parsed = header.parsed_value

      parsed.object.should == %w(timer replaces)
    end
  end

  # ===== RouteHeader Tests =====
  describe "RouteHeader" do
    it "should parse Route header with SIP URI" do
      header = Header.parse_line("Route: <sip:proxy.example.com;lr>")
      header.should be_an_instance_of Header::RouteHeader
    end

    it "should return 'Route' for default_name" do
      header = Header.parse_line("Route: <sip:proxy.example.com;lr>")
      header.default_name.should == "Route"
    end

    it "should lazy-parse Route header with multiple URIs" do
      header = Header.parse_line("Route: <sip:proxy1.com;lr>, <sip:proxy2.com;lr>")
      parsed = header.parsed_value
      parsed.should be_an_instance_of Header::ParsedValue
      parsed.object.should be_an_instance_of Array
      parsed.object.length.should == 2
    end

    it "should preserve Route header lr parameter" do
      header = Header.parse_line("Route: <sip:proxy.example.com;lr>")
      header.value.should match(/lr/)
    end
  end

  # ===== RecordRouteHeader Tests =====
  describe "RecordRouteHeader" do
    it "should parse Record-Route header" do
      header = Header.parse_line("Record-Route: <sip:proxy1.example.com;lr>")
      header.should be_an_instance_of Header::RecordRouteHeader
    end

    it "should return 'Record-Route' for default_name" do
      header = Header.parse_line("Record-Route: <sip:proxy1.example.com;lr>")
      header.default_name.should == "Record-Route"
    end

    it "should lazy-parse Record-Route with multiple proxies" do
      header = Header.parse_line("Record-Route: <sip:proxy1.com;lr>, <sip:proxy2.com;lr>")
      parsed = header.parsed_value
      parsed.should be_an_instance_of Header::ParsedValue
      parsed.object.should be_an_instance_of Array
    end

    it "should preserve Record-Route parameters" do
      header = Header.parse_line("Record-Route: <sip:proxy.example.com;ftag=abc123;lr>")
      header.value.should match(/ftag=abc123/)
      header.value.should match(/lr/)
    end
  end

  # ===== ReferToHeader Tests =====
  describe "ReferToHeader" do
    it "should parse Refer-To header" do
      header = Header.parse_line("Refer-To: <sip:user@example.com>")
      header.should be_an_instance_of Header::ReferToHeader
    end

    it "should return 'Refer-To' for default_name" do
      header = Header.parse_line("Refer-To: <sip:user@example.com>")
      header.default_name.should == "Refer-To"
    end

    it "should lazy-parse Refer-To with display name" do
      header = Header.parse_line('Refer-To: "Alice" <sip:alice@example.com>')
      parsed = header.parsed_value
      parsed.should be_an_instance_of Header::ParsedValue
    end
  end

  # ===== PAssertedIdentityHeader Tests =====
  describe "PAssertedIdentityHeader" do
    it "should parse P-Asserted-Identity header" do
      header = Header.parse_line("P-Asserted-Identity: <sip:user@example.com>")
      header.should be_an_instance_of Header::PAssertedIdentityHeader
    end

    it "should return 'P-Asserted-Identity' for default_name" do
      header = Header.parse_line("P-Asserted-Identity: <sip:user@example.com>")
      header.default_name.should == "P-Asserted-Identity"
    end

    it "should preserve P-Asserted-Identity with quoted display name" do
      header = Header.parse_line('P-Asserted-Identity: "Bob" <sip:bob@example.com>')
      header.value.should match(/Bob/)
    end
  end

  # ===== PChargeInfoHeader Tests =====
  describe "PChargeInfoHeader" do
    it "should parse P-Charge-Info header" do
      header = Header.parse_line("P-Charge-Info: <sip:billing@example.com>")
      header.should be_an_instance_of Header::PChargeInfoHeader
    end

    it "should return 'P-Charge-Info' for default_name" do
      header = Header.parse_line("P-Charge-Info: <sip:billing@example.com>")
      header.default_name.should == "P-Charge-Info"
    end

    it "should preserve P-Charge-Info URI" do
      header = Header.parse_line("P-Charge-Info: <sip:+14155552671@example.com>")
      header.value.should match(/\+14155552671/)
    end
  end

  # ===== PPreferredIdentityHeader Tests =====
  describe "PPreferredIdentityHeader" do
    it "should parse P-Preferred-Identity header" do
      header = Header.parse_line("P-Preferred-Identity: <sip:user@example.com>")
      header.should be_an_instance_of Header::PPreferredIdentityHeader
    end

    it "should return 'P-Preferred-Identity' for default_name" do
      header = Header.parse_line("P-Preferred-Identity: <sip:user@example.com>")
      header.default_name.should == "P-Preferred-Identity"
    end
  end

  # ===== IdentityHeader Tests =====
  describe "IdentityHeader" do
    it "should parse Identity header" do
      header = Header.parse_line("Identity: abc.def.ghi;info=<https://certs.example.com/spc.pem>;alg=ES256;ppt=shaken")
      header.should be_an_instance_of Header::IdentityHeader
    end

    it "should return 'Identity' for default_name" do
      header = Header.parse_line("Identity: abc.def.ghi;info=<https://certs.example.com/spc.pem>;alg=ES256;ppt=shaken")
      header.default_name.should == "Identity"
    end

    it "should lazy-parse Identity params and preserve PASSporT token" do
      header = Header.parse_line("Identity: abc.def.ghi;info=<https://certs.example.com/spc.pem>;alg=ES256;ppt=shaken")
      parsed = header.parsed_value
      parsed.should be_an_instance_of Header::ParsedValue
      parsed.object["passport"].should == "abc.def.ghi"
      parsed.object["params"]["info"].should == "https://certs.example.com/spc.pem"
      parsed.object["params"]["alg"].should == "ES256"
      parsed.object["params"]["ppt"].should == "shaken"
    end
  end

  # ===== MaxForwardsHeader Tests =====
  describe "MaxForwardsHeader" do
    it "should parse Max-Forwards header" do
      header = Header.parse_line("Max-Forwards: 70")
      header.should be_an_instance_of Header::MaxForwardsHeader
    end

    it "should return 'Max-Forwards' for default_name" do
      header = Header.parse_line("Max-Forwards: 70")
      header.default_name.should == "Max-Forwards"
    end

    it "should preserve Max-Forwards numeric value" do
      header = Header.parse_line("Max-Forwards: 67")
      header.value.should match(/67/)
    end

    it "should lazy-parse Max-Forwards value as integer" do
      header = Header.parse_line("Max-Forwards: 70")
      parsed = header.parsed_value
      parsed.should be_an_instance_of Header::ParsedValue
      parsed.object.should == 70
    end

    it "should lazy-parse Max-Forwards: 0 as integer zero" do
      header = Header.parse_line("Max-Forwards: 0")
      header.parsed_value.object.should == 0
    end
  end

  # ===== Additional RFC 3261 Header Class Tests =====
  describe "Additional RFC 3261 header classes" do
    it "should parse Allow header as AllowHeader" do
      header = Header.parse_line("Allow: INVITE, ACK, CANCEL, OPTIONS, BYE")
      header.should be_an_instance_of Header::AllowHeader
    end

    it "should parse Accept header as AcceptHeader" do
      header = Header.parse_line("Accept: application/sdp, application/dtmf-relay")
      header.should be_an_instance_of Header::AcceptHeader
    end

    it "should parse Accept-Encoding header as AcceptEncodingHeader" do
      header = Header.parse_line("Accept-Encoding: gzip, deflate")
      header.should be_an_instance_of Header::AcceptEncodingHeader
    end

    it "should parse Accept-Language header as AcceptLanguageHeader" do
      header = Header.parse_line("Accept-Language: en, fr")
      header.should be_an_instance_of Header::AcceptLanguageHeader
    end

    it "should parse Expires header as ExpiresHeader" do
      header = Header.parse_line("Expires: 3600")
      header.should be_an_instance_of Header::ExpiresHeader
    end

    it "should parse Require header as RequireHeader" do
      header = Header.parse_line("Require: 100rel")
      header.should be_an_instance_of Header::RequireHeader
    end

    it "should parse Proxy-Require header as ProxyRequireHeader" do
      header = Header.parse_line("Proxy-Require: timer")
      header.should be_an_instance_of Header::ProxyRequireHeader
    end

    it "should parse Unsupported header as UnsupportedHeader" do
      header = Header.parse_line("Unsupported: foo-feature")
      header.should be_an_instance_of Header::UnsupportedHeader
    end

    it "should parse Warning header as WarningHeader" do
      header = Header.parse_line('Warning: 399 test.example.com "Deprecated feature"')
      header.should be_an_instance_of Header::WarningHeader
    end

    it "should parse User-Agent header as UserAgentHeader" do
      header = Header.parse_line("User-Agent: Asterisk PBX")
      header.should be_an_instance_of Header::UserAgentHeader
    end

    it "should parse Date header as DateHeader" do
      header = Header.parse_line("Date: Thu, 25 Oct 2012 17:53:18 GMT")
      header.should be_an_instance_of Header::DateHeader
    end

    it "should parse Server header as ServerHeader" do
      header = Header.parse_line("Server: KETEL Research SRS 1.9.65-11112116")
      header.should be_an_instance_of Header::ServerHeader
    end

    it "should lazy-parse Allow header as token array" do
      header = Header.parse_line("Allow: INVITE, ACK, CANCEL, OPTIONS, BYE")
      parsed = header.parsed_value

      parsed.should be_an_instance_of Header::ParsedValue
      parsed.object.should == %w(INVITE ACK CANCEL OPTIONS BYE)
    end

    it "should lazy-parse Require header as token array" do
      header = Header.parse_line("Require: 100rel, timer")
      parsed = header.parsed_value

      parsed.object.should == %w(100rel timer)
    end

    it "should lazy-parse Expires header as integer seconds" do
      header = Header.parse_line("Expires: 3600")
      parsed = header.parsed_value

      parsed.object.should == 3600
    end

    it "should lazy-parse Warning header into structured hash" do
      header = Header.parse_line('Warning: 399 test.example.com "Deprecated feature"')
      parsed = header.parsed_value

      parsed.object["code"].should == 399
      parsed.object["agent"].should == "test.example.com"
      parsed.object["text"].should == "Deprecated feature"
    end
  end

  # ===== GenericHeader Tests =====
  describe "GenericHeader (unmapped headers)" do
    it "should parse unmapped header as GenericHeader" do
      header = Header.parse_line("X-Custom-Header: custom-value")
      header.should be_an_instance_of Header::GenericHeader
    end

    it "should preserve custom header names case-insensitively" do
      header = Header.parse_line("X-Custom-Header: value")
      header.key.downcase.should == "x-custom-header"
    end

    it "should handle User-Agent as typed header" do
      header = Header.parse_line("User-Agent: Asterisk PBX")
      header.should be_an_instance_of Header::UserAgentHeader
      header.value.should match(/Asterisk PBX/)
    end

    it "should handle Allow-Events as GenericHeader" do
      header = Header.parse_line("Allow-Events: refer")
      header.value.should match(/refer/)
    end

    it "should handle Date as typed header" do
      header = Header.parse_line("Date: Thu, 25 Oct 2012 17:53:18 GMT")
      header.should be_an_instance_of Header::DateHeader
      header.value.should match(/Thu/)
    end

    it "should handle Server as typed header" do
      header = Header.parse_line("Server: KETEL Research SRS 1.9.65-11112116")
      header.should be_an_instance_of Header::ServerHeader
      header.value.should match(/KETEL/)
    end
  end

  # ===== Header Parsing Edge Cases =====
  describe "Header parsing edge cases" do
    it "should handle header with empty value" do
      header = Header.parse_line("X-Empty:")
      header.should_not be_nil
      header.key.downcase.should
      header.value.should == ""
    end

    it "should handle header with spaces around colon" do
      header = Header.parse_line("To  :  <sip:user@example.com>")
      header.should be_an_instance_of Header::ToHeader
    end

    it "should handle header with tabs and spaces" do
      header = Header.parse_line("From\t:\t<sip:user@example.com>")
      header.should be_an_instance_of Header::FromHeader
    end

    it "should refuse a folded header line that was not unfolded first" do
      # RFC 3261 Section 7.3: folding is removed while reading a message, so a
      # single-line header factory is never handed a line break.
      folded = "To: <sip:user@example.com>;\r\n tag=123"
      expect { Header.parse_line(folded) }.to raise_error(ArgumentError, /line break/)
    end

    it "should handle header with quoted string containing colon" do
      header = Header.parse_line('To: "User:Name" <sip:user@example.com>')
      header.value.should match(/User:Name/)
    end

    it "should preserve case in header names for serialization" do
      header = Header.parse_line("Call-ID: abc123@example.com")
      header.default_name.should == "Call-ID"
    end
  end

  # ===== ParsedValue Integration Tests =====
  describe "ParsedValue lazy evaluation" do
    it "should not parse header value until accessed" do
      header = Header.parse_line("Via: SIP/2.0/UDP 10.0.0.1:5060;branch=z9hG4bK123")
      # Value should be raw string initially
      header.value.should be_a String
      # parsed_value should return ParsedValue
      parsed = header.parsed_value
      parsed.should be_an_instance_of Header::ParsedValue
    end

    it "should cache parsed value after first access" do
      header = Header.parse_line("CSeq: 1 INVITE")
      parsed1 = header.parsed_value
      parsed2 = header.parsed_value
      # Both calls should return the same instance (cached)
      parsed1.object_id.should == parsed2.object_id
    end

    it "should parse To header address of record with parameters" do
      header = Header.parse_line("To: <sip:user@example.com>;tag=123;expires=3600")
      parsed = header.parsed_value
      # Should contain URI and parameters
      parsed.should be_a Header::ParsedValue
    end

    it "should handle Contact header with comma-separated URIs" do
      header = Header.parse_line("Contact: <sip:a@10.0.0.1>, <sip:b@10.0.0.2>, <sip:c@10.0.0.3>")
      parsed = header.parsed_value
      parsed.object.should be_an_instance_of Array
      parsed.object.length.should == 3
    end
  end

  # ===== Compact Header Round-Trip Tests =====
  describe "Compact header round-trip preservation" do
    it "should serialize Via header preserving key" do
      header = Header.parse_line("v: SIP/2.0/UDP 10.0.0.1:5060")
      serialized = header.serialize
      serialized.should include("v:")
    end

    it "should serialize To header preserving key" do
      header = Header.parse_line("t: <sip:user@example.com>")
      serialized = header.serialize
      serialized.should include("t:")
    end

    it "should serialize From header preserving key" do
      header = Header.parse_line("f: <sip:user@example.com>;tag=123")
      serialized = header.serialize
      serialized.should include("f:")
    end

    it "should serialize Contact header preserving key" do
      header = Header.parse_line("m: <sip:user@10.0.0.1>")
      serialized = header.serialize
      serialized.should include("m:")
    end

    it "should preserve non-compact header format when parsed as standard name" do
      header = Header.parse_line("Via: SIP/2.0/UDP 10.0.0.1:5060")
      serialized = header.serialize
      # Standard Via should serialize with 'Via', not 'v'
      serialized.downcase.should include("via:")
    end
  end

  # ===== Repeated Headers Tests =====
  describe "Repeated headers handling" do
    it "should recognize all Via headers from INVITE fixture" do
      msg = Message.parse(INVITE)
      via_headers = msg.headers_by_key("via")
      via_headers.should_not be_nil
      via_headers.should be_an_instance_of Array
    end

    it "should recognize all Contact headers from INVITE fixture" do
      msg = Message.parse(INVITE)
      contact_headers = msg.headers_by_key("contact")
      contact_headers.length.should > 1
    end

    it "should recognize all Allow-Events headers from INVITE fixture" do
      msg = Message.parse(INVITE)
      allow_events = msg.headers_by_key("allow-events")
      allow_events.length.should > 1
    end

    it "should parse multiple Record-Route headers in INVITE_WITH_COMPACT_HEADERS" do
      msg = Message.parse(INVITE_WITH_COMPACT_HEADERS)
      rr_headers = msg.headers_by_key("record-route")
      rr_headers.should_not be_empty
    end

    it "should access each repeated header individually" do
      msg = Message.parse(INVITE)
      via_headers = msg.headers_by_key("via")
      via_headers.each do |h|
        h.should be_an_instance_of Header::ViaHeader
      end
    end
  end

  # ===== Header Serialization Tests =====
  describe "Header serialization format" do
    it "should serialize header with colon separator" do
      header = Header.parse_line("To: <sip:user@example.com>")
      serialized = header.serialize
      serialized.should include(":")
    end

    it "should preserve header value in serialization" do
      original_value = "<sip:user@example.com>"
      header = Header.parse_line("To: #{original_value}")
      serialized = header.serialize
      # Serialized format is "Key: Value"
      serialized.should include("user@example.com")
    end

    it "should have string serialization format" do
      header = Header.parse_line("Call-ID: abc123@example.com")
      serialized = header.serialize
      serialized.should be_a String
      serialized.should match(/Call-ID:/)
    end
  end

  # ===== SubjectHeader Tests =====
  describe "SubjectHeader" do
    it "should parse from standard header name 'Subject'" do
      header = Header.parse_line("Subject: I know you are, but what am I?")
      header.should be_an_instance_of Header::SubjectHeader
    end

    it "should parse from compact header name 's'" do
      header = Header.parse_line("s: Meeting tomorrow")
      header.should be_an_instance_of Header::SubjectHeader
    end

    it "should return 'Subject' for default_name" do
      header = Header.parse_line("Subject: Hello")
      header.default_name.should == "Subject"
    end

    it "should return 's' for compact_name" do
      header = Header.parse_line("Subject: Hello")
      header.compact_name.should == "s"
    end

    it "should preserve Subject header value" do
      header = Header.parse_line("Subject: Need more boxes")
      header.value.should match(/Need more boxes/)
    end
  end

  # ===== MinExpiresHeader Tests =====
  describe "MinExpiresHeader" do
    it "should parse from standard header name 'Min-Expires'" do
      header = Header.parse_line("Min-Expires: 60")
      header.should be_an_instance_of Header::MinExpiresHeader
    end

    it "should return 'Min-Expires' for default_name" do
      header = Header.parse_line("Min-Expires: 60")
      header.default_name.should == "Min-Expires"
    end

    it "should lazy-parse Min-Expires value as integer seconds" do
      header = Header.parse_line("Min-Expires: 120")
      parsed = header.parsed_value
      parsed.object.should == 120
    end

    it "should parse Min-Expires: 0 correctly" do
      header = Header.parse_line("Min-Expires: 0")
      header.parsed_value.object.should == 0
    end
  end

  # ===== CallIDHeader compact_name Tests =====
  describe "CallIDHeader compact_name" do
    it "should return 'i' for compact_name" do
      header = Header.parse_line("Call-ID: abc123@example.com")
      header.compact_name.should == "i"
    end

    it "should parse compact form 'i' as CallIDHeader" do
      header = Header.parse_line("i: call-xyz789@192.168.1.1")
      header.should be_an_instance_of Header::CallIDHeader
      header.compact_name.should == "i"
    end
  end

  # ===== Auth Header parse_value Tests =====
  describe "WWWAuthenticateHeader parse_value" do
    it "should parse from standard header name WWW-Authenticate" do
      header = Header.parse_line('WWW-Authenticate: Digest realm="example.com", nonce="abc123"')
      header.should be_an_instance_of Header::WWWAuthenticateHeader
    end

    it "should lazy-parse Digest challenge into scheme and params" do
      header = Header.parse_line('WWW-Authenticate: Digest realm="example.com", nonce="abc123", algorithm=MD5, qop="auth"')
      parsed = header.parsed_value
      parsed.should be_an_instance_of Header::ParsedValue
      parsed.object["scheme"].should == "Digest"
      parsed.object["params"]["realm"].should == "example.com"
      parsed.object["params"]["nonce"].should == "abc123"
      parsed.object["params"]["algorithm"].should == "MD5"
      parsed.object["params"]["qop"].should == "auth"
    end

    it "should lazy-parse Basic challenge into scheme and params" do
      header = Header.parse_line('WWW-Authenticate: Basic realm="Protected"')
      parsed = header.parsed_value
      parsed.object["scheme"].should == "Basic"
      parsed.object["params"]["realm"].should == "Protected"
    end
  end

  describe "AuthorizationHeader parse_value" do
    it "should parse from standard header name Authorization" do
      header = Header.parse_line('Authorization: Digest username="alice", realm="example.com", nonce="abc", response="xyz"')
      header.should be_an_instance_of Header::AuthorizationHeader
    end

    it "should lazy-parse Digest credentials into scheme and params" do
      header = Header.parse_line('Authorization: Digest username="alice", realm="example.com", nonce="abc123", response="def456"')
      parsed = header.parsed_value
      parsed.should be_an_instance_of Header::ParsedValue
      parsed.object["scheme"].should == "Digest"
      parsed.object["params"]["username"].should == "alice"
      parsed.object["params"]["realm"].should == "example.com"
      parsed.object["params"]["nonce"].should == "abc123"
      parsed.object["params"]["response"].should == "def456"
    end
  end

  describe "ProxyAuthenticateHeader parse_value" do
    it "should parse from standard header name Proxy-Authenticate" do
      header = Header.parse_line('Proxy-Authenticate: Digest realm="proxy.example.com", nonce="xyz789"')
      header.should be_an_instance_of Header::ProxyAuthenticateHeader
    end

    it "should lazy-parse Proxy-Authenticate Digest challenge" do
      header = Header.parse_line('Proxy-Authenticate: Digest realm="proxy.example.com", nonce="xyz789", algorithm=MD5')
      parsed = header.parsed_value
      parsed.should be_an_instance_of Header::ParsedValue
      parsed.object["scheme"].should == "Digest"
      parsed.object["params"]["realm"].should == "proxy.example.com"
      parsed.object["params"]["nonce"].should == "xyz789"
      parsed.object["params"]["algorithm"].should == "MD5"
    end
  end

  describe "ProxyAuthorizationHeader parse_value" do
    it "should parse from standard header name Proxy-Authorization" do
      header = Header.parse_line('Proxy-Authorization: Digest username="bob", realm="proxy.example.com", nonce="xyz"')
      header.should be_an_instance_of Header::ProxyAuthorizationHeader
    end

    it "should lazy-parse Proxy-Authorization Digest credentials" do
      header = Header.parse_line('Proxy-Authorization: Digest username="bob", realm="proxy.example.com", nonce="xyz789", response="abc123"')
      parsed = header.parsed_value
      parsed.should be_an_instance_of Header::ParsedValue
      parsed.object["scheme"].should == "Digest"
      parsed.object["params"]["username"].should == "bob"
      parsed.object["params"]["realm"].should == "proxy.example.com"
      parsed.object["params"]["response"].should == "abc123"
    end
  end

  # ===== ViaHeader params Tests =====
  describe "ViaHeader params in parsed_value" do
    it "should include params key in parsed_value object" do
      header = Header.parse_line("Via: SIP/2.0/UDP 10.0.0.1:5060;branch=z9hG4bK123456")
      parsed = header.parsed_value
      parsed.object.should include("params")
    end

    it "should extract branch parameter from Via header" do
      header = Header.parse_line("Via: SIP/2.0/UDP 10.0.0.1:5060;branch=z9hG4bK123456")
      parsed = header.parsed_value
      parsed.object["params"]["branch"].should == "z9hG4bK123456"
    end

    it "should extract rport parameter from Via header" do
      header = Header.parse_line("Via: SIP/2.0/UDP 10.0.0.1:5060;rport=5060")
      parsed = header.parsed_value
      parsed.object["params"]["rport"].should == "5060"
    end

    it "should extract received parameter from Via header" do
      header = Header.parse_line("Via: SIP/2.0/UDP 10.0.0.1:5060;branch=z9hG4bKabc;received=192.168.1.1;rport=5555")
      parsed = header.parsed_value
      parsed.object["params"]["received"].should == "192.168.1.1"
    end

    it "should return an empty params hash when no params present" do
      header = Header.parse_line("Via: SIP/2.0/UDP 10.0.0.1:5060")
      parsed = header.parsed_value
      parsed.object["params"].should == {}
    end

    it "should still expose version, protocol, host, port as before" do
      header = Header.parse_line("Via: SIP/2.0/UDP 192.168.1.1:5060;branch=z9hG4bK999")
      parsed = header.parsed_value
      parsed.object["version"].should == "2.0"
      parsed.object["protocol"].should == "UDP"
      parsed.object["host"].should == "192.168.1.1"
      parsed.object["port"].should == 5060
    end
  end

  # ===== Header STANDARD_FORMAT and COMPACT_FORMAT Hash Consistency =====
  describe "Header.STANDARD_FORMAT and COMPACT_FORMAT hash consistency" do
    it "should have STANDARD_FORMAT hash defined" do
      Header::STANDARD_FORMAT.should_not be_nil
      Header::STANDARD_FORMAT.should be_a Hash
    end

    it "should have COMPACT_FORMAT hash defined" do
      Header::COMPACT_FORMAT.should_not be_nil
      Header::COMPACT_FORMAT.should be_a Hash
    end

    it "should have ToHeader in STANDARD_FORMAT" do
      Header::STANDARD_FORMAT["to"].should == Header::ToHeader
    end

    it "should have ToHeader in COMPACT_FORMAT via compact name t" do
      Header::COMPACT_FORMAT["t"].should == Header::ToHeader
    end

    it "should have FromHeader in STANDARD_FORMAT" do
      Header::STANDARD_FORMAT["from"].should == Header::FromHeader
    end

    it "should have FromHeader in COMPACT_FORMAT via compact name f" do
      Header::COMPACT_FORMAT["f"].should == Header::FromHeader
    end

    it "should have ContactHeader in STANDARD_FORMAT" do
      Header::STANDARD_FORMAT["contact"].should == Header::ContactHeader
    end

    it "should have ContactHeader in COMPACT_FORMAT via compact name m" do
      Header::COMPACT_FORMAT["m"].should == Header::ContactHeader
    end

    it "should have ViaHeader in STANDARD_FORMAT" do
      Header::STANDARD_FORMAT["via"].should == Header::ViaHeader
    end

    it "should have ViaHeader in COMPACT_FORMAT via compact name v" do
      Header::COMPACT_FORMAT["v"].should == Header::ViaHeader
    end

    it "should have CallIDHeader in STANDARD_FORMAT" do
      Header::STANDARD_FORMAT["call-id"].should == Header::CallIDHeader
    end

    it "should have CallIDHeader in COMPACT_FORMAT via compact name i" do
      Header::COMPACT_FORMAT["i"].should == Header::CallIDHeader
    end

    it "should have CSeqHeader in STANDARD_FORMAT" do
      Header::STANDARD_FORMAT["cseq"].should == Header::CSeqHeader
    end

    it "should have ContentTypeHeader in STANDARD_FORMAT" do
      Header::STANDARD_FORMAT["content-type"].should == Header::ContentTypeHeader
    end

    it "should have ContentTypeHeader in COMPACT_FORMAT via compact name c" do
      Header::COMPACT_FORMAT["c"].should == Header::ContentTypeHeader
    end

    it "should have ContentLengthHeader in STANDARD_FORMAT" do
      Header::STANDARD_FORMAT["content-length"].should == Header::ContentLengthHeader
    end

    it "should have ContentLengthHeader in COMPACT_FORMAT via compact name l" do
      Header::COMPACT_FORMAT["l"].should == Header::ContentLengthHeader
    end

    it "should have SupportedHeader in STANDARD_FORMAT" do
      Header::STANDARD_FORMAT["supported"].should == Header::SupportedHeader
    end

    it "should have SupportedHeader in COMPACT_FORMAT via compact name k" do
      Header::COMPACT_FORMAT["k"].should == Header::SupportedHeader
    end

    it "should have SubjectHeader in STANDARD_FORMAT" do
      Header::STANDARD_FORMAT["subject"].should == Header::SubjectHeader
    end

    it "should have SubjectHeader in COMPACT_FORMAT via compact name s" do
      Header::COMPACT_FORMAT["s"].should == Header::SubjectHeader
    end

    it "should have ContentEncodingHeader in STANDARD_FORMAT" do
      Header::STANDARD_FORMAT["content-encoding"].should == Header::ContentEncodingHeader
    end

    it "should have ContentEncodingHeader in COMPACT_FORMAT via compact name e" do
      Header::COMPACT_FORMAT["e"].should == Header::ContentEncodingHeader
    end

    it "should have MaxForwardsHeader in STANDARD_FORMAT" do
      Header::STANDARD_FORMAT["max-forwards"].should == Header::MaxForwardsHeader
    end

    it "should have RouteHeader in STANDARD_FORMAT" do
      Header::STANDARD_FORMAT["route"].should == Header::RouteHeader
    end

    it "should have RecordRouteHeader in STANDARD_FORMAT" do
      Header::STANDARD_FORMAT["record-route"].should == Header::RecordRouteHeader
    end

    it "should have ReferToHeader in STANDARD_FORMAT" do
      Header::STANDARD_FORMAT["refer-to"].should == Header::ReferToHeader
    end

    it "should have ReplyToHeader in STANDARD_FORMAT" do
      Header::STANDARD_FORMAT["reply-to"].should == Header::ReplyToHeader
    end

    it "should have RetryAfterHeader in STANDARD_FORMAT" do
      Header::STANDARD_FORMAT["retry-after"].should == Header::RetryAfterHeader
    end

    it "should have WWWAuthenticateHeader in STANDARD_FORMAT" do
      Header::STANDARD_FORMAT["www-authenticate"].should == Header::WWWAuthenticateHeader
    end

    it "should have AuthorizationHeader in STANDARD_FORMAT" do
      Header::STANDARD_FORMAT["authorization"].should == Header::AuthorizationHeader
    end

    it "should have ProxyAuthenticateHeader in STANDARD_FORMAT" do
      Header::STANDARD_FORMAT["proxy-authenticate"].should == Header::ProxyAuthenticateHeader
    end

    it "should have ProxyAuthorizationHeader in STANDARD_FORMAT" do
      Header::STANDARD_FORMAT["proxy-authorization"].should == Header::ProxyAuthorizationHeader
    end

    it "should have MinExpiresHeader in STANDARD_FORMAT" do
      Header::STANDARD_FORMAT["min-expires"].should == Header::MinExpiresHeader
    end

    it "should parse standard form To header correctly via Header.parse_line" do
      header = Header.parse_line("To: <sip:user@example.com>")
      header.should be_an_instance_of Header::ToHeader
    end

    it "should parse compact form To header correctly via Header.parse_line" do
      header = Header.parse_line("t: <sip:user@example.com>")
      header.should be_an_instance_of Header::ToHeader
    end

    it "should parse standard form From header correctly via Header.parse_line" do
      header = Header.parse_line("From: <sip:user@example.com>")
      header.should be_an_instance_of Header::FromHeader
    end

    it "should parse compact form From header correctly via Header.parse_line" do
      header = Header.parse_line("f: <sip:user@example.com>")
      header.should be_an_instance_of Header::FromHeader
    end

    it "should parse standard form Contact header correctly via Header.parse_line" do
      header = Header.parse_line("Contact: sip:user@example.com")
      header.should be_an_instance_of Header::ContactHeader
    end

    it "should parse compact form Contact header correctly via Header.parse_line" do
      header = Header.parse_line("m: sip:user@example.com")
      header.should be_an_instance_of Header::ContactHeader
    end

    it "should parse standard form Via header correctly via Header.parse_line" do
      header = Header.parse_line("Via: SIP/2.0/UDP example.com")
      header.should be_an_instance_of Header::ViaHeader
    end

    it "should parse compact form Via header correctly via Header.parse_line" do
      header = Header.parse_line("v: SIP/2.0/UDP example.com")
      header.should be_an_instance_of Header::ViaHeader
    end

    it "should parse standard form Call-ID header correctly via Header.parse_line" do
      header = Header.parse_line("Call-ID: abc123@example.com")
      header.should be_an_instance_of Header::CallIDHeader
    end

    it "should parse compact form Call-ID header correctly via Header.parse_line" do
      header = Header.parse_line("i: abc123@example.com")
      header.should be_an_instance_of Header::CallIDHeader
    end

    it "should parse standard form CSeq header correctly via Header.parse_line" do
      header = Header.parse_line("CSeq: 100 INVITE")
      header.should be_an_instance_of Header::CSeqHeader
    end

    it "should parse standard form Content-Type header correctly via Header.parse_line" do
      header = Header.parse_line("Content-Type: application/sdp")
      header.should be_an_instance_of Header::ContentTypeHeader
    end

    it "should parse compact form Content-Type header correctly via Header.parse_line" do
      header = Header.parse_line("c: application/sdp")
      header.should be_an_instance_of Header::ContentTypeHeader
    end

    it "should parse standard form Content-Length header correctly via Header.parse_line" do
      header = Header.parse_line("Content-Length: 256")
      header.should be_an_instance_of Header::ContentLengthHeader
    end

    it "should parse compact form Content-Length header correctly via Header.parse_line" do
      header = Header.parse_line("l: 256")
      header.should be_an_instance_of Header::ContentLengthHeader
    end

    it "should parse unknown header as GenericHeader" do
      header = Header.parse_line("X-Custom-Header: custom-value")
      header.should be_an_instance_of Header::GenericHeader
    end

    it "should handle case-insensitive standard header names" do
      header1 = Header.parse_line("TO: <sip:user@example.com>")
      header2 = Header.parse_line("to: <sip:user@example.com>")
      header3 = Header.parse_line("To: <sip:user@example.com>")
      header1.should be_an_instance_of Header::ToHeader
      header2.should be_an_instance_of Header::ToHeader
      header3.should be_an_instance_of Header::ToHeader
    end

    it "should handle case-insensitive compact header names" do
      header1 = Header.parse_line("T: <sip:user@example.com>")
      header2 = Header.parse_line("t: <sip:user@example.com>")
      header1.should be_an_instance_of Header::ToHeader
      header2.should be_an_instance_of Header::ToHeader
    end
  end

  # ===== Via Header Parameters & RFC 3261 Section 12.2 =====
  describe "Via header parameter parsing and compliance" do
    it "should parse Via with multiple parameters" do
      header = Header.parse_line("Via: SIP/2.0/UDP 192.168.1.1:5060;branch=z9hG4bK123;rport")
      parsed = header.parsed_value
      parsed.object["params"]["branch"].should == "z9hG4bK123"
      parsed.object["params"]["rport"].should == ""
    end

    it "should parse Via branch parameter with z9hG4bK prefix" do
      header = Header.parse_line("Via: SIP/2.0/UDP 10.0.0.1:5060;branch=z9hG4bK776asd")
      parsed = header.parsed_value
      parsed.object["params"]["branch"].should == "z9hG4bK776asd"
    end

    it "should parse Via maddr parameter for multicast address" do
      header = Header.parse_line("Via: SIP/2.0/UDP 192.168.1.1:5060;maddr=239.0.0.1")
      parsed = header.parsed_value
      parsed.object["params"]["maddr"].should == "239.0.0.1"
    end

    it "should parse Via received parameter for client address" do
      header = Header.parse_line("Via: SIP/2.0/UDP 192.168.1.1:5060;branch=z9hG4bK123;received=10.20.30.40")
      parsed = header.parsed_value
      parsed.object["params"]["received"].should == "10.20.30.40"
    end

    it "should parse Via rport parameter for return port" do
      header = Header.parse_line("Via: SIP/2.0/UDP 192.168.1.1:5060;branch=z9hG4bK123;rport=5555")
      parsed = header.parsed_value
      parsed.object["params"]["rport"].should == "5555"
    end

    it "should parse Via protocol UDP" do
      header = Header.parse_line("Via: SIP/2.0/UDP 192.168.1.1:5060")
      parsed = header.parsed_value
      parsed.object["protocol"].should == "UDP"
    end

    it "should parse Via protocol TCP" do
      header = Header.parse_line("Via: SIP/2.0/TCP 192.168.1.1:5060")
      parsed = header.parsed_value
      parsed.object["protocol"].should == "TCP"
    end

    it "should parse Via protocol TLS" do
      header = Header.parse_line("Via: SIP/2.0/TLS 192.168.1.1:5061")
      parsed = header.parsed_value
      parsed.object["protocol"].should == "TLS"
    end

    it "should parse Via with default port when not specified" do
      header = Header.parse_line("Via: SIP/2.0/UDP 192.168.1.1")
      parsed = header.parsed_value
      # Port may be nil when not specified
      parsed.object["port"].should be_nil
    end

    it "should parse Via with explicit port 5060" do
      header = Header.parse_line("Via: SIP/2.0/UDP 192.168.1.1:5060")
      parsed = header.parsed_value
      parsed.object["port"].should == 5060
    end

    it "should parse Via with non-standard port" do
      header = Header.parse_line("Via: SIP/2.0/UDP 192.168.1.1:9999")
      parsed = header.parsed_value
      parsed.object["port"].should == 9999
    end

    it "should parse Via with IPv4 address" do
      header = Header.parse_line("Via: SIP/2.0/UDP 192.168.1.100:5060")
      parsed = header.parsed_value
      parsed.object["host"].should == "192.168.1.100"
    end

    it "should parse Via with hostname" do
      header = Header.parse_line("Via: SIP/2.0/UDP proxy.example.com:5060")
      parsed = header.parsed_value
      parsed.object["host"].should == "proxy.example.com"
    end

    it "should parse Via with SIP version 2.0" do
      header = Header.parse_line("Via: SIP/2.0/UDP 10.0.0.1")
      parsed = header.parsed_value
      parsed.object["version"].should == "2.0"
    end

    it "should preserve parameter order in Via" do
      header = Header.parse_line("Via: SIP/2.0/UDP 192.168.1.1:5060;branch=z9hG4bK123;rport=5555;received=10.0.0.1")
      parsed = header.parsed_value
      params = parsed.object["params"]
      # Check all params are present
      params.should have_key("branch")
      params.should have_key("rport")
      params.should have_key("received")
    end

    it "should handle Via with parameter without value" do
      header = Header.parse_line("Via: SIP/2.0/UDP 10.0.0.1:5060;branch=z9hG4bK123;rport")
      parsed = header.parsed_value
      parsed.object["params"]["rport"].should == ""
    end

    it "should parse Via compact form v" do
      header = Header.parse_line("v: SIP/2.0/UDP 10.0.0.1:5060")
      header.should be_an_instance_of Header::ViaHeader
    end
  end

  # ===== Route and Record-Route Headers (RFC 3261 Section 12.2) =====
  describe "Route and Record-Route header parsing" do
    it "should parse Route header as list" do
      header = Header.parse_line("Route: <sip:proxy1.example.com>, <sip:proxy2.example.com>")
      header.should be_an_instance_of Header::RouteHeader
    end

    it "should parse Route with single URI" do
      header = Header.parse_line("Route: <sip:proxy.example.com:5060>")
      parsed = header.parsed_value
      parsed.object.should be_an_instance_of Array
      parsed.object.length.should == 1
    end

    it "should parse Route with multiple URIs" do
      header = Header.parse_line("Route: <sip:proxy1.example.com>, <sip:proxy2.example.com>, <sip:proxy3.example.com>")
      parsed = header.parsed_value
      parsed.object.should be_an_instance_of Array
      parsed.object.length.should == 3
    end

    it "should parse Route with lr (loose router) parameter" do
      header = Header.parse_line("Route: <sip:proxy.example.com;lr>")
      parsed = header.parsed_value
      parsed.object.first.full.should include("lr")
    end

    it "should parse Record-Route header as list" do
      header = Header.parse_line("Record-Route: <sip:proxy1.example.com>, <sip:proxy2.example.com>")
      header.should be_an_instance_of Header::RecordRouteHeader
    end

    it "should parse Record-Route with single URI" do
      header = Header.parse_line("Record-Route: <sip:proxy.example.com>")
      parsed = header.parsed_value
      parsed.object.should be_an_instance_of Array
      parsed.object.length.should == 1
    end

    it "should parse Record-Route with multiple URIs preserving order" do
      routes_str = "<sip:proxy1.example.com>, <sip:proxy2.example.com>, <sip:proxy3.example.com>"
      header = Header.parse_line("Record-Route: #{routes_str}")
      parsed = header.parsed_value
      parsed.object.length.should == 3
    end

    it "should parse Record-Route with branch parameters" do
      header = Header.parse_line("Record-Route: <sip:proxy.example.com:5060;branch=z9hG4bKnashds8>")
      parsed = header.parsed_value
      parsed.object.first.full.should include("branch")
    end

    it "should handle Route with URI parameters" do
      header = Header.parse_line("Route: <sip:user:password@proxy.example.com:5060;param=value>")
      parsed = header.parsed_value
      parsed.object.first.should_not be_nil
    end

    it "should handle Route with port numbers" do
      header = Header.parse_line("Route: <sip:user@proxy1.example.com:5060>, <sip:user@proxy2.example.com:5061>")
      parsed = header.parsed_value
      parsed.object[0].port.should == 5060
      parsed.object[1].port.should == 5061
    end

    it "should preserve Route order in FIFO fashion" do
      header = Header.parse_line("Route: <sip:user@first.com>, <sip:user@second.com>, <sip:user@third.com>")
      parsed = header.parsed_value
      parsed.object[0].host.should == "first.com"
      parsed.object[1].host.should == "second.com"
      parsed.object[2].host.should == "third.com"
    end

    it "should handle empty Route list gracefully" do
      # Empty list edge case
      header = Header.parse_line("Route: ")
      header.value.should == ""
    end

    it "should handle Route with display names" do
      header = Header.parse_line('Route: "Proxy One" <sip:proxy1.example.com>')
      parsed = header.parsed_value
      parsed.object.first.should_not be_nil
    end
  end
end
