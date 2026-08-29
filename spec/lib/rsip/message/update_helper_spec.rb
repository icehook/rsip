require "spec_helper"

include RSIP::Message

describe RSIP::Message::UpdateHelper do
  describe ".build_update" do
    let(:request) do
      UpdateHelper.build_update(
        "sip:bob@example.com",
        :body => 'v=0\r\no=user 0 0 IN IP4 192.0.2.10\r\ns=-\r\nc=IN IP4 192.0.2.10\r\nt=0 0\r\nm=audio 49170 RTP/AVP 0',
        :from => "<sip:alice@example.com>;tag=a1",
        :to => "<sip:bob@example.com>",
        :call_id => "update-123@example.com",
        :cseq => 42,
        :via => "SIP/2.0/UDP 192.0.2.10:5060;branch=z9hG4bK-upd1"
      )
    end

    it "returns a SIPRequest" do
      request.should be_an_instance_of(SIPRequest)
    end

    it "uses UPDATE as method" do
      request.method.should == "UPDATE"
    end

    it "builds an UPDATE request" do
      request.method.should == "UPDATE"
    end

    it "keeps target URI in request line" do
      request.heading[:uri].full.should == "sip:bob@example.com"
    end

    it "keeps From header value" do
      request.headers_by_key("from").first.value.should == "<sip:alice@example.com>;tag=a1"
    end

    it "keeps To header value" do
      request.headers_by_key("to").first.value.should == "<sip:bob@example.com>"
    end

    it "keeps Call-ID header value" do
      request.headers_by_key("call-id").first.value.should == "update-123@example.com"
    end

    it "builds CSeq with UPDATE method token" do
      request.headers_by_key("cseq").first.value.should == "42 UPDATE"
    end

    it "adds Max-Forwards header with default value" do
      request.headers_by_key("max-forwards").first.value.to_i.should == 70
    end

    it "keeps Via header when provided" do
      via = request.headers_by_key("via").first
      via.should_not be_nil
      via.value.should include("branch=z9hG4bK-upd1")
    end

    it "preserves body content" do
      request.body.should == 'v=0\r\no=user 0 0 IN IP4 192.0.2.10\r\ns=-\r\nc=IN IP4 192.0.2.10\r\nt=0 0\r\nm=audio 49170 RTP/AVP 0'
    end

    it "defaults Content-Type to application/sdp when body present but no content_type arg" do
      ct = request.headers_by_key("content-type").first
      ct.should_not be_nil
      ct.value.should == "application/sdp"
    end

    it "sets Content-Length to body bytesize" do
      cl = request.headers_by_key("content-length").first
      cl.should_not be_nil
      cl.value.to_i.should == 'v=0\r\no=user 0 0 IN IP4 192.0.2.10\r\ns=-\r\nc=IN IP4 192.0.2.10\r\nt=0 0\r\nm=audio 49170 RTP/AVP 0'.bytesize
    end

    it "round-trips through serialization and parse" do
      reparsed = Message.parse(request.to_sip_string)

      reparsed.should be_an_instance_of(SIPRequest)
      reparsed.method.should == "UPDATE"
    end

    it "keeps explicit Content-Type when provided" do
      explicit = UpdateHelper.build_update(
        "sip:bob@example.com",
        :body => '{"msg":"hi"}',
        :from => "<sip:alice@example.com>;tag=a1",
        :to => "<sip:bob@example.com>",
        :call_id => "update-124@example.com",
        :cseq => 43,
        :content_type => "application/json"
      )

      explicit.headers_by_key("content-type").first.value.should == "application/json"
    end

    it "supports empty body and sets Content-Length to zero" do
      empty = UpdateHelper.build_update(
        "sip:bob@example.com",
        :body => "",
        :from => "<sip:alice@example.com>;tag=a1",
        :to => "<sip:bob@example.com>",
        :call_id => "update-empty@example.com",
        :cseq => 44
      )

      empty.body.to_s.should == ""
      empty.headers_by_key("content-length").first.value.to_i.should == 0
    end

    it "handles UTF-8 body with correct bytesize" do
      body = "hello cafe ☕".encode("utf-8")
      utf8 = UpdateHelper.build_update(
        "sip:bob@example.com",
        :body => body,
        :from => "<sip:alice@example.com>;tag=a1",
        :to => "<sip:bob@example.com>",
        :call_id => "update-utf8@example.com",
        :cseq => 45
      )

      utf8.headers_by_key("content-length").first.value.to_i.should == body.bytesize
      Message.parse(utf8.to_sip_string).body.should == body
    end

    it "handles large body payloads" do
      big_body = "a" * 4096
      big = UpdateHelper.build_update(
        "sip:bob@example.com",
        :body => big_body,
        :from => "<sip:alice@example.com>;tag=a1",
        :to => "<sip:bob@example.com>",
        :call_id => "update-big@example.com",
        :cseq => 46
      )

      big.headers_by_key("content-length").first.value.to_i.should == 4096
      Message.parse(big.to_sip_string).body.length.should == 4096
    end

    it "accepts custom Max-Forwards value" do
      custom = UpdateHelper.build_update(
        "sip:bob@example.com",
        :body => "ping",
        :from => "<sip:alice@example.com>;tag=a1",
        :to => "<sip:bob@example.com>",
        :call_id => "update-mf@example.com",
        :cseq => 47,
        :max_forwards => 12
      )

      custom.headers_by_key("max-forwards").first.value.to_i.should == 12
    end

    it "allows omitted Via header" do
      novia = UpdateHelper.build_update(
        "sip:bob@example.com",
        :body => "ping",
        :from => "<sip:alice@example.com>;tag=a1",
        :to => "<sip:bob@example.com>",
        :call_id => "update-novia@example.com",
        :cseq => 48
      )

      novia.headers_by_key("via").should be_empty
    end

    it "appends additional headers when provided" do
      extra = Header.parse_line("X-Trace-ID: abc123")
      with_extra = UpdateHelper.build_update(
        "sip:bob@example.com",
        :body => "ping",
        :from => "<sip:alice@example.com>;tag=a1",
        :to => "<sip:bob@example.com>",
        :call_id => "update-extra@example.com",
        :cseq => 49,
        :additional_headers => [extra]
      )

      with_extra.headers_by_key("x-trace-id").first.value.should == "abc123"
    end
  end

  describe ".update_request?" do
    it "returns true for an UPDATE request" do
      req = UpdateHelper.build_update(
        "sip:bob@example.com",
        :body => "",
        :from => "<sip:alice@example.com>;tag=a1",
        :to => "<sip:bob@example.com>",
        :call_id => "update-detect@example.com",
        :cseq => 50
      )

      UpdateHelper.update_request?(req).should == true
    end

    it "returns false for a non-UPDATE request" do
      invite = Message.parse(
        "INVITE sip:callee@example.com SIP/2.0\r\n" \
        "Call-ID: test-invite@uac.example.com\r\n" \
        "From: \"Caller\" <sip:caller@uac.example.com>;tag=local-tag\r\n" \
        "To: <sip:callee@example.com>\r\n" \
        "CSeq: 1 INVITE\r\n" \
        "Via: SIP/2.0/UDP 192.168.1.1:5060;branch=z9hG4bKtest\r\n" \
        "Content-Length: 0\r\n" \
        "\r\n"
      )

      UpdateHelper.update_request?(invite).should == false
    end

    it "returns false for a BYE request" do
      bye = Message.parse(
        "BYE sip:callee@example.com SIP/2.0\r\n" \
        "Call-ID: test-bye@uac.example.com\r\n" \
        "From: \"Caller\" <sip:caller@uac.example.com>;tag=local-tag\r\n" \
        "To: <sip:callee@example.com>;tag=remote-tag\r\n" \
        "CSeq: 2 BYE\r\n" \
        "Via: SIP/2.0/UDP 192.168.1.1:5060;branch=z9hG4bKbye\r\n" \
        "Content-Length: 0\r\n" \
        "\r\n"
      )

      UpdateHelper.update_request?(bye).should == false
    end

    it "returns false for a response" do
      response = Message.parse(
        "SIP/2.0 200 OK\r\n" \
        "Call-ID: test-resp@uac.example.com\r\n" \
        "From: \"Caller\" <sip:caller@uac.example.com>;tag=local-tag\r\n" \
        "To: <sip:callee@example.com>;tag=remote-tag\r\n" \
        "CSeq: 1 INVITE\r\n" \
        "Via: SIP/2.0/UDP 192.168.1.1:5060;branch=z9hG4bKtest\r\n" \
        "Content-Length: 0\r\n" \
        "\r\n"
      )

      UpdateHelper.update_request?(response).should == false
    end
  end
end
