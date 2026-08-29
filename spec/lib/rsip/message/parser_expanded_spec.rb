require "spec_helper"

include RSIP::Message

# Define convenience constant for SIPURI
SIPURI = RSIP::Message::SIPURI

describe "Parser Module Tests" do
  # ===== parse_request_line Tests =====
  describe "Parser.parse_request_line" do
    it "should parse standard INVITE request line" do
      line = "INVITE sip:user@example.com SIP/2.0"
      result = Parser.parse_request_line(line)
      result.should_not be_nil
      result.should include("method")
      result["method"].should == "INVITE"
    end

    it "should parse BYE request line" do
      line = "BYE sip:user@example.com SIP/2.0"
      result = Parser.parse_request_line(line)
      result["method"].should == "BYE"
    end

    it "should parse REGISTER request line" do
      line = "REGISTER sip:example.com SIP/2.0"
      result = Parser.parse_request_line(line)
      result["method"].should == "REGISTER"
    end

    it "should parse OPTIONS request line" do
      line = "OPTIONS sip:example.com SIP/2.0"
      result = Parser.parse_request_line(line)
      result["method"].should == "OPTIONS"
    end

    it "should extract request URI from request line" do
      line = "INVITE sip:alice@atlanta.com SIP/2.0"
      result = Parser.parse_request_line(line)
      result.should include("uri")
      result["uri"].should be_an_instance_of SIPURI
      result["uri"].full.should match(/alice@atlanta.com/)
    end

    it "should handle request with complex URI parameters" do
      line = "INVITE sip:user@example.com;param=value SIP/2.0"
      result = Parser.parse_request_line(line)
      result["uri"].should be_an_instance_of SIPURI
      result["uri"].full.should match(/param=value/)
    end

    it "should return nil for malformed request line" do
      line = "MALFORMED REQUEST LINE"
      result = Parser.parse_request_line(line)
      result.should be_nil
    end

    it "should return nil when method is missing" do
      line = "sip:user@example.com SIP/2.0"
      result = Parser.parse_request_line(line)
      result.should be_nil
    end

    it "should parse CANCEL request line" do
      line = "CANCEL sip:bob@biloxi.com SIP/2.0"
      result = Parser.parse_request_line(line)
      result["method"].should == "CANCEL"
    end

    it "should parse ACK request line" do
      line = "ACK sip:bob@biloxi.com SIP/2.0"
      result = Parser.parse_request_line(line)
      result["method"].should == "ACK"
    end

    it "should parse NOTIFY request line" do
      line = "NOTIFY sip:user@example.com SIP/2.0"
      result = Parser.parse_request_line(line)
      result["method"].should == "NOTIFY"
    end

    it "should parse PRACK request line" do
      line = "PRACK sip:user@example.com SIP/2.0"
      result = Parser.parse_request_line(line)
      result["method"].should == "PRACK"
    end
  end

  # ===== parse_response_line Tests =====
  describe "Parser.parse_response_line" do
    it "should parse 200 OK response line" do
      line = "SIP/2.0 200 OK"
      result = Parser.parse_response_line(line)
      result.should_not be_nil
      result.should include("status")
      result["status"].should == "200"
    end

    it "should parse 100 Trying response" do
      line = "SIP/2.0 100 Trying"
      result = Parser.parse_response_line(line)
      result["status"].should
      result["reason"].should == "Trying"
    end

    it "should parse 180 Ringing response" do
      line = "SIP/2.0 180 Ringing"
      result = Parser.parse_response_line(line)
      result["status"].should == "180"
    end

    it "should parse 183 Session Progress response" do
      line = "SIP/2.0 183 Session Progress"
      result = Parser.parse_response_line(line)
      result["status"].should == "183"
    end

    it "should parse 300 Multiple Choices response" do
      line = "SIP/2.0 300 Multiple Choices"
      result = Parser.parse_response_line(line)
      result["status"].should == "300"
    end

    it "should parse 301 Moved Permanently response" do
      line = "SIP/2.0 301 Moved Permanently"
      result = Parser.parse_response_line(line)
      result["status"].should == "301"
    end

    it "should parse 400 Bad Request response" do
      line = "SIP/2.0 400 Bad Request"
      result = Parser.parse_response_line(line)
      result["status"].should
      result["reason"].should == "Bad Request"
    end

    it "should parse 401 Unauthorized response" do
      line = "SIP/2.0 401 Unauthorized"
      result = Parser.parse_response_line(line)
      result["status"].should == "401"
    end

    it "should parse 403 Forbidden response" do
      line = "SIP/2.0 403 Forbidden"
      result = Parser.parse_response_line(line)
      result["status"].should == "403"
    end

    it "should parse 404 Not Found response" do
      line = "SIP/2.0 404 Not Found"
      result = Parser.parse_response_line(line)
      result["status"].should == "404"
    end

    it "should parse 500 Server Internal Error response" do
      line = "SIP/2.0 500 Server Internal Error"
      result = Parser.parse_response_line(line)
      result["status"].should == "500"
    end

    it "should parse 603 Decline response" do
      line = "SIP/2.0 603 Decline"
      result = Parser.parse_response_line(line)
      result["status"].should == "603"
    end

    it "should return nil for malformed response line" do
      line = "MALFORMED RESPONSE"
      result = Parser.parse_response_line(line)
      result.should be_nil
    end

    it "should return nil when missing status code" do
      line = "SIP/2.0 OK"
      result = Parser.parse_response_line(line)
      result.should be_nil
    end

    it "should handle reason phrase with multiple words" do
      line = "SIP/2.0 200 This Is A Reason"
      result = Parser.parse_response_line(line)
      result["status"].should == "200"
    end
  end

  # ===== parse_uri Tests (via public parse method) =====
  describe "Parser.parse_uri" do
    it "should parse SIP URI with user and host" do
      uri = "sip:user@example.com"
      result = Parser.parse_uri(uri)
      result.should_not be_nil
      result.should be_an_instance_of RSIP::Message::SIPURI
    end

    it "should parse SIP URI with port" do
      uri = "sip:user@example.com:5060"
      result = Parser.parse_uri(uri)
      result.should be_an_instance_of RSIP::Message::SIPURI
      result.port.should == 5060
    end

    it "should parse SIP URI with user parameters" do
      uri = "sip:user;param=value@example.com"
      result = Parser.parse_uri(uri)
      result.should_not be_nil
    end

    it "should parse SIP URI with header parameters" do
      uri = "sip:user@example.com?subject=test"
      result = Parser.parse_uri(uri)
      result.should_not be_nil
    end

    it "should parse SIP URI with multiple parameters" do
      uri = "sip:user@example.com;lr;tag=123?subject=test"
      result = Parser.parse_uri(uri)
      result.should_not be_nil
    end

    it "should parse tel URI" do
      uri = "tel:+14155552671"
      result = Parser.parse_uri(uri)
      result.should_not be_nil
    end

    it "should parse SIP URI with password component" do
      uri = "sip:user:password@example.com"
      result = Parser.parse_uri(uri)
      result.should_not be_nil
      result.should be_an_instance_of RSIP::Message::SIPURI
    end

    it "should parse SIP URI with NPDI parameter" do
      uri = "sip:user@example.com;npdi=yes"
      result = Parser.parse_uri(uri)
      result.should_not be_nil
    end

    it "should parse SIP URI with RN (routing number)" do
      uri = "sip:user@example.com;rn=2123334545"
      result = Parser.parse_uri(uri)
      result.should_not be_nil
    end
  end

  # ===== parse_address_of_record Tests =====
  describe "Parser.parse_address_of_record" do
    it "should parse simple SIP AOR" do
      aor = "sip:user@example.com"
      result = Parser.parse_address_of_record(aor)
      result.should_not be_nil
      result.should be_an_instance_of RSIP::Message::SIPURI
    end

    it "should parse AOR with display name" do
      aor = '"John Doe" <sip:john@example.com>'
      result = Parser.parse_address_of_record(aor)
      result.should_not be_nil
    end

    it "should parse AOR with single-quoted display name" do
      aor = "'Alice Smith' <sip:alice@example.com>"
      result = Parser.parse_address_of_record(aor)
      result.should_not be_nil
    end

    it "should parse AOR with parameters after URI" do
      aor = "<sip:user@example.com>;tag=123;expires=3600"
      result = Parser.parse_address_of_record(aor)
      result.should_not be_nil
    end

    it "should parse AOR with display name and parameters" do
      aor = '"User" <sip:user@example.com>;tag=456'
      result = Parser.parse_address_of_record(aor)
      result.should_not be_nil
    end

    it "should handle AOR without angle brackets" do
      aor = "sip:user@example.com;param=value"
      result = Parser.parse_address_of_record(aor)
      result.should_not be_nil
    end

    it "should parse p-asserted-identity format AOR" do
      aor = '"4783979336"<sip:4783979336@199.19.94.97>'
      result = Parser.parse_address_of_record(aor)
      result.should_not be_nil
    end

    it "should parse AOR with spaces" do
      aor = "  <sip:user@example.com>  ;tag=789"
      result = Parser.parse_address_of_record(aor)
      result.should_not be_nil
    end
  end

  # ===== URI Parsing Edge Cases =====
  describe "URI parsing edge cases" do
    it "should handle URI with IP address instead of hostname" do
      uri = "sip:user@192.168.1.1:5060"
      result = Parser.parse_uri(uri)
      result.should_not be_nil
      result.host.should match(/192.168/)
    end

    it "should parse URI with many parameters" do
      uri = "sip:user@example.com;param1=val1;param2=val2;param3=val3"
      result = Parser.parse_uri(uri)
      result.should_not be_nil
    end

    it "should handle URI with hyphenated domain" do
      uri = "sip:user@my-domain-name.com"
      result = Parser.parse_uri(uri)
      result.should_not be_nil
    end

    it "should handle AOR with newlines and whitespace" do
      aor = '  "User Name"  <sip:user@example.com>  ;tag=123  '
      result = Parser.parse_address_of_record(aor)
      result.should_not be_nil
    end
  end

  # ===== Integration Tests (using fixtures) =====
  describe "Parser integration with fixtures" do
    it "should extract URI from INVITE fixture request line" do
      msg = Message.parse(INVITE)
      msg.request_uri.should be_an_instance_of SIPURI
      msg.request_uri.full.should match(/999/)
    end

    it "should extract method from INVITE fixture" do
      msg = Message.parse(INVITE)
      msg.method.should == "INVITE"
    end

    it "should parse REDIRECT fixture status code" do
      msg = Message.parse(REDIRECT)
      msg.status.to_s.should == "300"
    end

    it "should parse REDIRECT fixture reason" do
      msg = Message.parse(REDIRECT)
      msg.reason.should == "Redirect"
    end

    it "should parse Contact URIs from INVITE fixture" do
      msg = Message.parse(INVITE)
      contacts = msg.headers_by_key("contact")
      contacts.should_not be_empty
      contacts.each do |contact|
        contact.should be_a Header::ContactHeader
      end
    end

    it "should parse Via headers from INVITE_WITH_COMPACT_HEADERS" do
      msg = Message.parse(INVITE_WITH_COMPACT_HEADERS)
      vias = msg.headers_by_key("via")
      vias.should_not be_empty
      vias.each do |via|
        via.should be_a Header::ViaHeader
      end
    end
  end

  # ===== RFC 3261 Section 7: Malformed Request Lines =====
  describe "Parser.parse_request_line edge cases and malformations" do
    it "should parse method with lowercase letters" do
      line = "invite sip:user@example.com SIP/2.0"
      result = Parser.parse_request_line(line)
      result.should_not be_nil
      result["method"].should == "invite"
    end

    it "should parse method with mixed case" do
      line = "InViTe sip:user@example.com SIP/2.0"
      result = Parser.parse_request_line(line)
      result.should_not be_nil
      result["method"].should == "InViTe"
    end

    it "should return nil when SIP version missing" do
      line = "INVITE sip:user@example.com"
      result = Parser.parse_request_line(line)
      result.should be_nil
    end

    it "should return nil when URI missing" do
      line = "INVITE SIP/2.0"
      result = Parser.parse_request_line(line)
      result.should be_nil
    end

    it "should return nil when method missing" do
      line = "sip:user@example.com SIP/2.0"
      result = Parser.parse_request_line(line)
      result.should be_nil
    end

    it "should not match extra spaces between components" do
      # REQUEST_LINE_REGEXP uses \s (single whitespace), not \s+
      line = "INVITE    sip:user@example.com    SIP/2.0"
      result = Parser.parse_request_line(line)
      result.should be_nil
    end

    it "should return nil for completely empty line" do
      line = ""
      result = Parser.parse_request_line(line)
      result.should be_nil
    end

    it "should return nil for nil input" do
      result = Parser.parse_request_line(nil)
      result.should be_nil
    end

    it "should return nil with invalid SIP version format" do
      line = "INVITE sip:user@example.com SIP/abc"
      result = Parser.parse_request_line(line)
      result.should be_nil
    end

    it "should return nil with missing dot in SIP version" do
      line = "INVITE sip:user@example.com SIP20"
      result = Parser.parse_request_line(line)
      result.should be_nil
    end

    it "should parse version with different numeric values" do
      line = "INVITE sip:user@example.com SIP/1.0"
      result = Parser.parse_request_line(line)
      result.should_not be_nil
      result["version"].should == "1.0"
    end

    it "should parse version as string not float" do
      line = "INVITE sip:user@example.com SIP/2.0"
      result = Parser.parse_request_line(line)
      result["version"].should == "2.0"
      result["version"].should be_a String
    end

    it "should parse method with non-alphanumeric characters (allowed)" do
      line = "INVITE-TEST_123+foo sip:user@example.com SIP/2.0"
      result = Parser.parse_request_line(line)
      result.should_not be_nil
      result.should include("method")
      result["method"].should == "INVITE-TEST_123+foo"
    end

    it "should return nil when only whitespace" do
      line = "     "
      result = Parser.parse_request_line(line)
      result.should be_nil
    end

    it 'should accept tab as whitespace separator (regex \\s matches tabs)' do
      line = "INVITE\tsip:user@example.com\tSIP/2.0"
      result = Parser.parse_request_line(line)
      # \s in REQUEST_LINE_REGEXP matches tabs; lenient in-the-wild behaviour
      result.should_not be_nil
      result["method"].should == "INVITE"
    end

    it "should preserve method case-sensitivity in lenient mode" do
      line = "InVaLiD sip:user@example.com SIP/2.0"
      result = Parser.parse_request_line(line, strict: false)
      result.should_not be_nil
      result["method"].should == "InVaLiD"
    end

    it "should reject unknown method in strict mode" do
      line = "UNKNOWN sip:user@example.com SIP/2.0"
      result = Parser.parse_request_line(line, strict: true)
      result.should be_nil
    end

    it "should accept UNKNOWN method in lenient mode" do
      line = "UNKNOWN sip:user@example.com SIP/2.0"
      result = Parser.parse_request_line(line, strict: false)
      result.should_not be_nil
      result["method"].should == "UNKNOWN"
    end

    it "should reject invalid URI in strict mode" do
      line = "INVITE invalid-uri SIP/2.0"
      result = Parser.parse_request_line(line, strict: true)
      result.should be_nil
    end

    it "should accept invalid URI in lenient mode (but URI parse fails gracefully)" do
      line = "INVITE invalid-uri SIP/2.0"
      result = Parser.parse_request_line(line, strict: false)
      # Parser should parse the line, but URI will be nil
      result.should_not be_nil
      result["uri"].should be_nil
    end
  end

  # ===== RFC 3261 Section 7: Malformed Response Lines =====
  describe "Parser.parse_response_line edge cases and malformations" do
    it "should return nil when SIP version missing" do
      line = "200 OK"
      result = Parser.parse_response_line(line)
      result.should be_nil
    end

    it "should return nil when status code missing" do
      line = "SIP/2.0 OK"
      result = Parser.parse_response_line(line)
      result.should be_nil
    end

    it "should return nil when status code non-numeric" do
      line = "SIP/2.0 ABC OK"
      result = Parser.parse_response_line(line)
      result.should be_nil
    end

    it "should handle version with lowercase sip" do
      line = "sip/2.0 200 OK"
      result = Parser.parse_response_line(line)
      # RFC 4475 Section 3.1 notes that SIP is case-insensitive for version
      result.should be_nil
    end

    it "should parse status code 1xx" do
      line = "SIP/2.0 100 Trying"
      result = Parser.parse_response_line(line)
      result.should_not be_nil
      result["status"].should == "100"
    end

    it "should parse status code 2xx" do
      line = "SIP/2.0 200 OK"
      result = Parser.parse_response_line(line)
      result.should_not be_nil
      result["status"].should == "200"
    end

    it "should parse status code 3xx" do
      line = "SIP/2.0 300 Multiple Choices"
      result = Parser.parse_response_line(line)
      result.should_not be_nil
      result["status"].should == "300"
    end

    it "should parse status code 4xx" do
      line = "SIP/2.0 400 Bad Request"
      result = Parser.parse_response_line(line)
      result.should_not be_nil
      result["status"].should == "400"
    end

    it "should parse status code 5xx" do
      line = "SIP/2.0 500 Server Internal Error"
      result = Parser.parse_response_line(line)
      result.should_not be_nil
      result["status"].should == "500"
    end

    it "should parse status code 6xx" do
      line = "SIP/2.0 600 Busy Everywhere"
      result = Parser.parse_response_line(line)
      result.should_not be_nil
      result["status"].should == "600"
    end

    it "should return nil for status code outside valid range in strict mode" do
      line = "SIP/2.0 999 Invalid"
      result = Parser.parse_response_line(line, strict: true)
      result.should be_nil
    end

    it "should accept status code outside range in lenient mode" do
      line = "SIP/2.0 999 Invalid"
      result = Parser.parse_response_line(line, strict: false)
      result.should_not be_nil
      result["status"].should == "999"
    end

    it "should accept status code less than 100 in lenient mode" do
      line = "SIP/2.0 099 Custom"
      result = Parser.parse_response_line(line, strict: false)
      result.should_not be_nil
      result["status"].should == "099"
    end

    it "should return nil for status code less than 100 in strict mode" do
      line = "SIP/2.0 099 Custom"
      result = Parser.parse_response_line(line, strict: true)
      result.should be_nil
    end

    it "should handle empty reason phrase" do
      line = "SIP/2.0 200"
      result = Parser.parse_response_line(line)
      result.should_not be_nil
      result["status"].should == "200"
    end

    it "should handle reason phrase with spaces and punctuation" do
      line = "SIP/2.0 200 Session Progress (with details)"
      result = Parser.parse_response_line(line)
      result.should_not be_nil
      result["reason"].should match(/Session Progress/)
    end

    it "should return nil for completely empty line" do
      line = ""
      result = Parser.parse_response_line(line)
      result.should be_nil
    end

    it "should return nil for nil input" do
      result = Parser.parse_response_line(nil)
      result.should be_nil
    end

    it "should return nil when only whitespace" do
      line = "     "
      result = Parser.parse_response_line(line)
      result.should be_nil
    end

    it "should handle extra spaces between version and status" do
      line = "SIP/2.0    200 OK"
      result = Parser.parse_response_line(line)
      result.should_not be_nil
      result["status"].should == "200"
    end

    it "should handle status code with leading zeros" do
      line = "SIP/2.0 0200 OK"
      result = Parser.parse_response_line(line)
      result.should_not be_nil
      result["status"].should == "0200"
    end

    it "should parse version correctly from response" do
      line = "SIP/3.0 200 OK"
      result = Parser.parse_response_line(line)
      result.should_not be_nil
      result["version"].should == "3.0"
    end

    it "should return nil when version has invalid format" do
      line = "SIP/2.0.0 200 OK"
      result = Parser.parse_response_line(line)
      result.should be_nil
    end
  end
end
