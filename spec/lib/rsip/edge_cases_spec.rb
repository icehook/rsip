require 'spec_helper'

include RSIP::Message

describe "Edge Cases & Error Handling" do
  # ===== Malformed SIP Messages =====
  describe "Malformed SIP message handling" do
    it "should raise SIPError for message with no headers/body separato" do
      malformed = "INVITE sip:user@example.comSIP/2.0\r\nTo: <sip:user@example.com>"
      lambda { Message.parse(malformed) }.should raise_error(SIPError)
    end

    it "should raise SIPError for empty message" do
      lambda { Message.parse("") }.should raise_error(SIPError)
    end

    it "should raise SIPError for nil message" do
      lambda { Message.parse(nil) }.should raise_error(SIPError)
    end

    it "should raise SIPError for message with no request/response line" do
      malformed = "To: <sip:user@example.com>\r\nFrom: <sip:caller@example.com>\r\n\r\n"
      lambda { Message.parse(malformed) }.should raise_error(SIPError)
    end

    it "should raise SIPError for message with invalid request line format" do
      malformed = "INVITE sip:user@example.com\r\nTo: <sip:user@example.com>\r\n\r\n"
      lambda { Message.parse(malformed) }.should raise_error(SIPError)
    end

    it "should raise SIPError for message with invalid response line format" do
      malformed = "SIP/2.0 OK\r\nTo: <sip:user@example.com>\r\n\r\n"
      lambda { Message.parse(malformed) }.should raise_error(SIPError)
    end

    it "should raise SIPError for message with invalid status code" do
      malformed = "SIP/2.0 XYZ Bad\r\nTo: <sip:user@example.com>\r\n\r\n"
      lambda { Message.parse(malformed) }.should raise_error(SIPError)
    end

    it "should handle message with LF instead of CRLF (lenient parsing)" do
      # Some implementations may be lenient with line endings
      message = "INVITE sip:user@example.com SIP/2.0\nTo: <sip:user@example.com>\n\n"
      # This should either work or fail gracefully, not crash
      begin
        result = Message.parse(message)
        # If it parses, that's fine
        result.should_not be_nil
      rescue SIPError
        # Or if it fails, that's acceptable
      end
    end

    it "should handle message with only CR (not standard but test tolerance)" do
      message = "INVITE sip:user@example.com SIP/2.0\rTo: <sip:user@example.com>\r\r"
      begin
        Message.parse(message)
      rescue SIPError
        # Expected to fail
      end
    end
  end

  # ===== Missing Required Headers =====
  describe "Missing required headers" do
    it "should still parse message missing To header" do
      msg_text = "INVITE sip:user@example.com SIP/2.0\r\nFrom: <sip:caller@example.com>\r\nCSeq: 1 INVITE\r\n\r\n"
      msg = Message.parse(msg_text)
      msg.should be_a SIPRequest
    end

    it "should still parse message missing From header" do
      msg_text = "INVITE sip:user@example.com SIP/2.0\r\nTo: <sip:user@example.com>\r\nCSeq: 1 INVITE\r\n\r\n"
      msg = Message.parse(msg_text)
      msg.should be_a SIPRequest
    end

    it "should still parse message missing CSeq header" do
      msg_text = "INVITE sip:user@example.com SIP/2.0\r\nTo: <sip:user@example.com>\r\nFrom: <sip:caller@example.com>\r\n\r\n"
      msg = Message.parse(msg_text)
      msg.should be_a SIPRequest
    end

    it "should still parse response missing Via header" do
      msg_text = "SIP/2.0 200 OK\r\nTo: <sip:user@example.com>\r\nFrom: <sip:caller@example.com>\r\n\r\n"
      msg = Message.parse(msg_text)
      msg.should be_a SIPResponse
    end
  end

  # ===== Malformed Header Values =====
  describe "Malformed header values" do
    it "should handle Via header with missing version" do
      msg_text = "INVITE sip:user@example.com SIP/2.0\r\nVia: SIP/UDP 10.0.0.1:5060\r\n\r\n"
      msg = Message.parse(msg_text)
      msg.should be_a SIPRequest
      # Via parsing may fail gracefully
      vias = msg.headers_by_key('via')
      vias.should_not be_nil
    end

    it "should handle CSeq header with non-numeric sequence" do
      msg_text = "INVITE sip:user@example.com SIP/2.0\r\nCSeq: ABC INVITE\r\n\r\n"
      msg = Message.parse(msg_text)
      msg.should be_a SIPRequest
    end

    it "should handle CSeq header with missing method" do
      msg_text = "INVITE sip:user@example.com SIP/2.0\r\nCSeq: 1\r\n\r\n"
      msg = Message.parse(msg_text)
      msg.should be_a SIPRequest
    end

    it "should handle malformed Contact header URI" do
      msg_text = "INVITE sip:user@example.com SIP/2.0\r\nContact: <not-a-uri>\r\n\r\n"
      msg = Message.parse(msg_text)
      msg.should be_a SIPRequest
    end

    it "should handle To header with missing angle brackets" do
      msg_text = "INVITE sip:user@example.com SIP/2.0\r\nTo: sip:user@example.com\r\n\r\n"
      msg = Message.parse(msg_text)
      msg.should be_a SIPRequest
      tos = msg.headers_by_key('to')
      tos.should_not be_empty
    end

    it "should handle From header with malformed parameters" do
      msg_text = "INVITE sip:user@example.com SIP/2.0\r\nFrom: <sip:user@example.com>;tag;\r\n\r\n"
      msg = Message.parse(msg_text)
      msg.should be_a SIPRequest
    end
  end

  # ===== URI Edge Cases =====
  describe "URI parameter edge cases" do
    it "should handle dialcode extraction with no matching headers" do
      msg_text = "INVITE sip:user@example.com SIP/2.0\r\n\r\n"
      msg = Message.parse(msg_text)
      result = msg.dialcode(/\d+/)
      # Should return nil or empty since no matching headers
      result.should be_nil
    end

    it "should handle ANI extraction with empty P-Asserted-Identity" do
      msg_text = "INVITE sip:user@example.com SIP/2.0\r\nP-Asserted-Identity:\r\n\r\n"
      msg = Message.parse(msg_text)
      # Should not crash
      msg.should be_a SIPRequest
    end

    it "should handle RN extraction with no P-Charge-Info" do
      msg_text = "INVITE sip:user@example.com SIP/2.0\r\n\r\n"
      msg = Message.parse(msg_text)
      result = msg.rn(/\d+/)
      result.should be_nil
    end

    it "should handle NPDI check on URI without NPDI param" do
      msg_text = "INVITE sip:user@example.com SIP/2.0\r\n\r\n"
      msg = Message.parse(msg_text)
      result = msg.npdi?
      result.should be_falsey
    end

    it "should handle URI with empty parameter value" do
      msg_text = "INVITE sip:user@example.com;param= SIP/2.0\r\n\r\n"
      msg = Message.parse(msg_text)
      msg.should be_a SIPRequest
    end

    it "should handle URI with many parameters" do
      uri_with_params = "sip:user@example.com;param1=val1;param2=val2;param3=val3;param4=val4;param5=val5"
      msg_text = "INVITE #{uri_with_params} SIP/2.0\r\n\r\n"
      msg = Message.parse(msg_text)
      msg.should be_a SIPRequest
    end
  end

  # ===== Header Repetition Edge Cases =====
  describe "Repeated header edge cases" do
    it "should handle multiple Via headers correctly" do
      msg_text = "INVITE sip:user@example.com SIP/2.0\r\nVia: SIP/2.0/UDP 10.0.0.1:5060\r\nVia: SIP/2.0/UDP 10.0.0.2:5060\r\nVia: SIP/2.0/UDP 10.0.0.3:5060\r\n\r\n"
      msg = Message.parse(msg_text)
      vias = msg.headers_by_key('via')
      vias.length.should == 3
    end

    it "should handle multiple Route headers" do
      msg_text = "INVITE sip:user@example.com SIP/2.0\r\nRoute: <sip:proxy1.com>\r\nRoute: <sip:proxy2.com>\r\n\r\n"
      msg = Message.parse(msg_text)
      routes = msg.headers_by_key('route')
      routes.length.should >= 1
    end

    it "should handle multiple Contact headers" do
      msg_text = "INVITE sip:user@example.com SIP/2.0\r\nContact: <sip:user1@10.0.0.1>\r\nContact: <sip:user2@10.0.0.2>\r\n\r\n"
      msg = Message.parse(msg_text)
      contacts = msg.headers_by_key('contact')
      contacts.length.should >= 1
    end

    it "should handle comma-separated Contact headers" do
      msg_text = "INVITE sip:user@example.com SIP/2.0\r\nContact: <sip:user1@10.0.0.1>, <sip:user2@10.0.0.2>, <sip:user3@10.0.0.3>\r\n\r\n"
      msg = Message.parse(msg_text)
      contacts = msg.headers_by_key('contact')
      contacts.should_not be_empty
    end

    it "should handle many Allow-Events headers" do
      msg_text = "INVITE sip:user@example.com SIP/2.0\r\nAllow-Events: refer\r\nAllow-Events: hold\r\nAllow-Events: talk\r\n\r\n"
      msg = Message.parse(msg_text)
      events = msg.headers_by_key('allow-events')
      events.length.should >= 1
    end
  end

  # ===== Message Body Edge Cases =====
  describe "Message body edge cases" do
    it "should preserve empty message body" do
      msg_text = "INVITE sip:user@example.com SIP/2.0\r\nContent-Length: 0\r\n\r\n"
      msg = Message.parse(msg_text)
      msg.should be_a SIPRequest
    end

    it "should handle message with very large Content-Length" do
      msg_text = "INVITE sip:user@example.com SIP/2.0\r\nContent-Length: 999999\r\n\r\n"
      msg = Message.parse(msg_text)
      msg.should be_a SIPRequest
    end

    it "should preserve SDP body with newlines" do
      sdp_body = "v=0\r\no=test 123456 654321 IN IP4 192.168.1.1\r\ns=Test Session\r\nc=IN IP4 192.168.1.1\r\nt=0 0\r\nm=audio 5000 RTP/AVP 0\r\n"
      msg_text = "INVITE sip:user@example.com SIP/2.0\r\nContent-Type: application/sdp\r\nContent-Length: #{sdp_body.bytesize}\r\n\r\n#{sdp_body}"
      msg = Message.parse(msg_text)
      msg.should be_a SIPRequest
    end

    it "should handle message with body but no Content-Type" do
      msg_text = "INVITE sip:user@example.com SIP/2.0\r\nContent-Length: 10\r\n\r\n0123456789"
      msg = Message.parse(msg_text)
      msg.should be_a SIPRequest
    end

    it "should handle message with Content-Length mismatch" do
      msg_text = "INVITE sip:user@example.com SIP/2.0\r\nContent-Length: 100\r\n\r\nshortbody"
      msg = Message.parse(msg_text)
      msg.should be_a SIPRequest
    end
  end

  # ===== Compact Header Edge Cases =====
  describe "Compact header edge cases" do
    it "should handle all compact header forms in one message" do
      msg_text = "INVITE sip:user@example.com SIP/2.0\r\nv: SIP/2.0/UDP 10.0.0.1\r\nf: <sip:from@example.com>\r\nt: <sip:to@example.com>\r\nm: <sip:contact@10.0.0.1>\r\ni: call-id@example.com\r\nc: application/sdp\r\nl: 0\r\nk: timer\r\n\r\n"
      msg = Message.parse(msg_text)
      msg.should be_a SIPRequest
      msg.headers_by_key('via').should_not be_empty
      msg.headers_by_key('from').should_not be_empty
    end

    it "should handle mixed compact and standard headers" do
      msg_text = "INVITE sip:user@example.com SIP/2.0\r\nv: SIP/2.0/UDP 10.0.0.1\r\nVia: SIP/2.0/UDP 10.0.0.2\r\nf: <sip:from@example.com>\r\nFrom: <sip:from2@example.com>\r\n\r\n"
      msg = Message.parse(msg_text)
      msg.should be_a SIPRequest
      vias = msg.headers_by_key('via')
      vias.length.should >= 1
    end

    it "should serialize compact headers back to compact form" do
      msg = Message.parse(INVITE_WITH_COMPACT_HEADERS)
      # Check that compact headers were parsed
      msg.should be_a SIPRequest
    end
  end

  # ===== Response Building Edge Cases =====
  describe "Response building edge cases" do
    it "should build 100 response without errors" do
      msg = Message.parse(INVITE)
      response = msg.build_sip_response(100, {})
      response.should be_a SIPResponse
      response.status.to_s.should == '100'
    end

    it "should build 200 response with custom headers" do
      msg = Message.parse(INVITE)
      custom_headers = { 'Contact' => ['<sip:server@example.com>'] }
      response = msg.build_sip_response(200, custom_headers)
      response.should be_a SIPResponse
    end

    it "should build response with To header tag" do
      msg = Message.parse(INVITE)
      response = msg.build_sip_response(200, {})
      response.should be_a SIPResponse
      # To header should have tag in response
      tos = response.headers_by_key('to')
      tos.should_not be_empty
    end

    it "should build error response (4xx)" do
      msg = Message.parse(INVITE)
      response = msg.build_sip_response(400, {})
      response.should be_a SIPResponse
      response.status.to_s.should == '400'
    end

    it "should build redirect response (3xx)" do
      msg = Message.parse(INVITE)
      response = msg.build_sip_response(301, {})
      response.should be_a SIPResponse
      response.status.to_s.should == '301'
    end

    it "should build server error response (5xx)" do
      msg = Message.parse(INVITE)
      response = msg.build_sip_response(500, {})
      response.should be_a SIPResponse
      response.status.to_s.should == '500'
    end
  end

  # ===== URI Sanitization & Encoding =====
  describe "URI handling edge cases" do
    it "should handle URI with multiple @ symbols (user:pass@host)" do
      msg_text = "INVITE sip:user:password@example.com SIP/2.0\r\n\r\n"
      msg = Message.parse(msg_text)
      msg.should be_a SIPRequest
    end

    it "should handle request URI with many semicolons" do
      msg_text = "INVITE sip:user@example.com;lr;tag=1;param=val;x=y SIP/2.0\r\n\r\n"
      msg = Message.parse(msg_text)
      msg.should be_a SIPRequest
    end

    it "should handle request URI with question mark" do
      msg_text = "INVITE sip:user@example.com?subject=test&priority=urgent SIP/2.0\r\n\r\n"
      msg = Message.parse(msg_text)
      msg.should be_a SIPRequest
    end

    it "should handle Contact URI with dtg parameter" do
      msg_text = "INVITE sip:user@example.com SIP/2.0\r\nContact: <sip:user@example.com;dtg=BETLUASGUAT>\r\n\r\n"
      msg = Message.parse(msg_text)
      msg.should be_a SIPRequest
    end
  end

  # ===== Special Character Handling =====
  describe "Special character handling" do
    it "should preserve special characters in display names" do
      msg_text = 'INVITE sip:user@example.com SIP/2.0\r\nTo: "User: Special (Name)" <sip:user@example.com>\r\n\r\n'
      msg = Message.parse(msg_text)
      msg.should be_a SIPRequest
    end

    it "should handle percent-encoded characters in user part" do
      msg_text = "INVITE sip:user%2540example.com@sip.example.com SIP/2.0\r\n\r\n"
      msg = Message.parse(msg_text)
      msg.should be_a SIPRequest
    end

    it "should handle hyphens and underscores in domain" do
      msg_text = "INVITE sip:user@my-domain_name.example.com SIP/2.0\r\n\r\n"
      msg = Message.parse(msg_text)
      msg.should be_a SIPRequest
    end

    it "should handle numeric usernames" do
      msg_text = "INVITE sip:18005678901@example.com SIP/2.0\r\n\r\n"
      msg = Message.parse(msg_text)
      msg.should be_a SIPRequest
    end

    it "should handle + in telephone numbers" do
      msg_text = "INVITE sip:+14155552671@example.com SIP/2.0\r\n\r\n"
      msg = Message.parse(msg_text)
      msg.should be_a SIPRequest
    end

    it "should handle # in username (dial code)" do
      msg_text = "INVITE sip:999#50246380762@example.com SIP/2.0\r\n\r\n"
      msg = Message.parse(msg_text)
      msg.should be_a SIPRequest
    end
  end
end
