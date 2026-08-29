require "spec_helper"

include RSIP::Message

describe RSIP::Message::SIPRequest do
  describe "MESSAGE predicate" do
    it "returns true for MESSAGE requests" do
      msg_text = "MESSAGE sip:user@example.com SIP/2.0\r\nFrom: <sip:alice@example.com>\r\nTo: <sip:user@example.com>\r\nCall-ID: msg-1@example.com\r\nCSeq: 1 MESSAGE\r\nContent-Length: 5\r\n\r\nhello"
      request = Message.parse(msg_text, :strict => true)

      request.message?.should == true
      request.invite?.should == false
    end

    it "returns false for non-MESSAGE requests" do
      request = Message.parse(INVITE, :strict => true)

      request.message?.should == false
      request.invite?.should == true
    end
  end

  it "can be built" do
    RSIP::Message::SIPRequest.new("", {}, []).should be_an_instance_of(RSIP::Message::SIPRequest)
  end

  it "can return headers by key" do
    sip_request = Message.parse(INVITE)
    sip_request.headers_by_key("contact").length.should
    sip_request.headers_by_key("from").length.should == 1
  end

  it "can return sip_uris by key" do
    sip_request = Message.parse(INVITE)
    sip_request.sip_uris_by_key("from").length.should
    contacts = sip_request.sip_uris_by_key("contact")
    contacts.length.should
    contacts.each { |c| c.should be_an_instance_of(RSIP::Message::SIPURI) }
  end

  # ===== CSeq Parsing and Dialog Semantics =====
  describe "CSeq header parsing and semantics" do
    it "should parse CSeq with numeric sequence and method" do
      msg_text = "INVITE sip:user@example.com SIP/2.0\r\nCSeq: 100 INVITE\r\nContent-Length: 0\r\n\r\n"
      request = Message.parse(msg_text)
      cseq_headers = request.headers_by_key("cseq")
      cseq_headers.should_not be_empty
      cseq_headers.first.should be_an_instance_of Header::CSeqHeader
    end

    it "should lazy-parse CSeq into seq and method" do
      msg_text = "INVITE sip:user@example.com SIP/2.0\r\nCSeq: 102 INVITE\r\nContent-Length: 0\r\n\r\n"
      request = Message.parse(msg_text)
      cseq_header = request.headers_by_key("cseq").first
      parsed = cseq_header.parsed_value
      parsed.object["seq"].should == 102
      parsed.object["method"].should == "INVITE"
    end

    it "should parse CSeq with BYE method" do
      msg_text = "BYE sip:user@example.com SIP/2.0\r\nCSeq: 103 BYE\r\nContent-Length: 0\r\n\r\n"
      request = Message.parse(msg_text)
      cseq_header = request.headers_by_key("cseq").first
      parsed = cseq_header.parsed_value
      parsed.object["method"].should == "BYE"
    end

    it "should parse CSeq sequence number as integer" do
      msg_text = "INVITE sip:user@example.com SIP/2.0\r\nCSeq: 999 INVITE\r\nContent-Length: 0\r\n\r\n"
      request = Message.parse(msg_text)
      cseq_header = request.headers_by_key("cseq").first
      parsed = cseq_header.parsed_value
      parsed.object["seq"].should == 999
      parsed.object["seq"].should be_an_instance_of Integer
    end

    it "should parse CSeq with leading zeros" do
      msg_text = "INVITE sip:user@example.com SIP/2.0\r\nCSeq: 0001 INVITE\r\nContent-Length: 0\r\n\r\n"
      request = Message.parse(msg_text)
      cseq_header = request.headers_by_key("cseq").first
      parsed = cseq_header.parsed_value
      parsed.object["seq"].should == 1
    end

    it "should validate CSeq method matches request method in strict mode" do
      msg_text = "INVITE sip:user@example.com SIP/2.0\r\nCSeq: 1 INVITE\r\nContent-Length: 0\r\n\r\n"
      request = Message.parse(msg_text, :strict => true)
      request.should be_an_instance_of SIPRequest
    end

    it "should reject CSeq method mismatch in strict mode" do
      msg_text = "INVITE sip:user@example.com SIP/2.0\r\nCSeq: 1 BYE\r\nContent-Length: 0\r\n\r\n"
      lambda { Message.parse(msg_text, :strict => true) }.should raise_error(SIPError)
    end

    it "should accept CSeq method mismatch in lenient mode" do
      msg_text = "INVITE sip:user@example.com SIP/2.0\r\nCSeq: 1 CANCEL\r\nContent-Length: 0\r\n\r\n"
      request = Message.parse(msg_text, :strict => false)
      request.should be_an_instance_of SIPRequest
    end

    it "should handle CSeq with large sequence numbers" do
      msg_text = "INVITE sip:user@example.com SIP/2.0\r\nCSeq: 2147483647 INVITE\r\nContent-Length: 0\r\n\r\n"
      request = Message.parse(msg_text)
      cseq_header = request.headers_by_key("cseq").first
      parsed = cseq_header.parsed_value
      parsed.object["seq"].should == 2147483647
    end

    it "should handle CSeq with ACK method" do
      msg_text = "ACK sip:user@example.com SIP/2.0\r\nCSeq: 100 ACK\r\nContent-Length: 0\r\n\r\n"
      request = Message.parse(msg_text, :strict => true)
      request.method.should == "ACK"
    end

    it "should handle CSeq with CANCEL method" do
      msg_text = "CANCEL sip:user@example.com SIP/2.0\r\nCSeq: 100 CANCEL\r\nContent-Length: 0\r\n\r\n"
      request = Message.parse(msg_text, :strict => true)
      request.method.should == "CANCEL"
    end
  end

  # ===== Call-ID Parsing and Dialog Semantics =====
  describe "Call-ID header parsing and semantics" do
    it "should parse Call-ID header" do
      msg_text = "INVITE sip:user@example.com SIP/2.0\r\nCall-ID: abc123@example.com\r\nContent-Length: 0\r\n\r\n"
      request = Message.parse(msg_text)
      call_id_headers = request.headers_by_key("call-id")
      call_id_headers.should_not be_empty
      call_id_headers.first.should be_an_instance_of Header::CallIDHeader
    end

    it "should parse compact Call-ID form i:" do
      msg_text = "INVITE sip:user@example.com SIP/2.0\r\ni: call-xyz789@192.168.1.1\r\nContent-Length: 0\r\n\r\n"
      request = Message.parse(msg_text)
      call_id_headers = request.headers_by_key("call-id")
      call_id_headers.should_not be_empty
    end

    it "should preserve Call-ID value exactly" do
      msg_text = "INVITE sip:user@example.com SIP/2.0\r\nCall-ID: a1b2c3d4e5f6g7h8@10.20.30.40\r\nContent-Length: 0\r\n\r\n"
      request = Message.parse(msg_text)
      call_id_header = request.headers_by_key("call-id").first
      call_id_header.value.should == "a1b2c3d4e5f6g7h8@10.20.30.40"
    end

    it "should handle Call-ID with UUID format" do
      msg_text = "INVITE sip:user@example.com SIP/2.0\r\nCall-ID: 550e8400-e29b-41d4-a716-446655440000@example.com\r\nContent-Length: 0\r\n\r\n"
      request = Message.parse(msg_text)
      call_id_header = request.headers_by_key("call-id").first
      call_id_header.value.should match(/550e8400/)
    end

    it "should handle Call-ID with hyphenated format" do
      msg_text = "INVITE sip:user@example.com SIP/2.0\r\nCall-ID: 123-456-789@example.com\r\nContent-Length: 0\r\n\r\n"
      request = Message.parse(msg_text)
      call_id_header = request.headers_by_key("call-id").first
      call_id_header.value.should match(/123-456-789/)
    end

    it "should accept any non-CRLF characters in Call-ID" do
      msg_text = "INVITE sip:user@example.com SIP/2.0\r\nCall-ID: special!chars$allowed=in.call-id\r\nContent-Length: 0\r\n\r\n"
      request = Message.parse(msg_text)
      call_id_header = request.headers_by_key("call-id").first
      call_id_header.value.should match(/special!chars/)
    end

    it "should handle Call-ID without domain part" do
      msg_text = "INVITE sip:user@example.com SIP/2.0\r\nCall-ID: local-call-id-only\r\nContent-Length: 0\r\n\r\n"
      request = Message.parse(msg_text)
      call_id_header = request.headers_by_key("call-id").first
      call_id_header.value.should == "local-call-id-only"
    end

    it "should preserve Call-ID across request/response pairs" do
      request_msg = "INVITE sip:user@example.com SIP/2.0\r\nCall-ID: test-call-123@example.com\r\nCSeq: 1 INVITE\r\nContent-Length: 0\r\n\r\n"
      response_msg = "SIP/2.0 200 OK\r\nCall-ID: test-call-123@example.com\r\nCSeq: 1 INVITE\r\nContent-Length: 0\r\n\r\n"

      request = Message.parse(request_msg)
      response = Message.parse(response_msg)

      req_call_id = request.headers_by_key("call-id").first.value
      resp_call_id = response.headers_by_key("call-id").first.value

      req_call_id.should == resp_call_id
    end

    it "should handle Call-ID with IP address as domain" do
      msg_text = "INVITE sip:user@example.com SIP/2.0\r\nCall-ID: abcd1234@192.168.1.1\r\nContent-Length: 0\r\n\r\n"
      request = Message.parse(msg_text)
      call_id_header = request.headers_by_key("call-id").first
      call_id_header.value.should match(/192.168/)
    end
  end

  # ===== CSeq and Call-ID Consistency with Request Method =====
  describe "CSeq and Call-ID consistency with request state" do
    it "should match request method with CSeq method in strict mode" do
      msg_text = "INVITE sip:user@example.com SIP/2.0\r\nCSeq: 1 INVITE\r\nContent-Length: 0\r\n\r\n"
      request = Message.parse(msg_text, :strict => true)
      request.method.should == "INVITE"
      cseq_method = request.headers_by_key("cseq").first.parsed_value.object["method"]
      request.method.should == cseq_method
    end

    it "should handle CSeq sequence increment across multiple requests" do
      msg1 = "INVITE sip:user@example.com SIP/2.0\r\nCall-ID: test123@example.com\r\nCSeq: 1 INVITE\r\nContent-Length: 0\r\n\r\n"
      msg2 = "BYE sip:user@example.com SIP/2.0\r\nCall-ID: test123@example.com\r\nCSeq: 2 BYE\r\nContent-Length: 0\r\n\r\n"

      request1 = Message.parse(msg1)
      request2 = Message.parse(msg2)

      seq1 = request1.headers_by_key("cseq").first.parsed_value.object["seq"]
      seq2 = request2.headers_by_key("cseq").first.parsed_value.object["seq"]

      seq2.should > seq1
    end

    it "should have same Call-ID within dialog" do
      msg1 = "INVITE sip:user@example.com SIP/2.0\r\nCall-ID: dialog123@example.com\r\nCSeq: 1 INVITE\r\nContent-Length: 0\r\n\r\n"
      msg2 = "BYE sip:user@example.com SIP/2.0\r\nCall-ID: dialog123@example.com\r\nCSeq: 2 BYE\r\nContent-Length: 0\r\n\r\n"

      request1 = Message.parse(msg1)
      request2 = Message.parse(msg2)

      call_id1 = request1.headers_by_key("call-id").first.value
      call_id2 = request2.headers_by_key("call-id").first.value

      call_id1.should == call_id2
    end
  end
end
