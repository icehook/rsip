require "spec_helper"

include RSIP::Message

describe RSIP::Message::MessageHelper do
  describe ".build_message" do
    let(:request) do
      MessageHelper.build_message(
        "sip:bob@example.com",
        :body => "hello world",
        :from => "<sip:alice@example.com>;tag=a1",
        :to => "<sip:bob@example.com>",
        :call_id => "msg-123@example.com",
        :cseq => 42,
        :via => "SIP/2.0/UDP 192.0.2.10:5060;branch=z9hG4bK-msg1"
      )
    end

    it "returns a SIPRequest" do
      request.should be_an_instance_of(SIPRequest)
    end

    it "uses MESSAGE as method" do
      request.method.should == "MESSAGE"
    end

    it "builds a MESSAGE request" do
      request.method.should == "MESSAGE"
      request.message?.should == true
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
      request.headers_by_key("call-id").first.value.should == "msg-123@example.com"
    end

    it "builds CSeq with MESSAGE method token" do
      request.headers_by_key("cseq").first.value.should == "42 MESSAGE"
    end

    it "adds Max-Forwards header with default value" do
      request.headers_by_key("max-forwards").first.value.to_i.should == 70
    end

    it "keeps Via header when provided" do
      via = request.headers_by_key("via").first
      via.should_not be_nil
      via.value.should include("branch=z9hG4bK-msg1")
    end

    it "preserves body content" do
      request.body.should == "hello world"
    end

    it "defaults Content-Type to text/plain when not provided" do
      ct = request.headers_by_key("content-type").first
      ct.should_not be_nil
      ct.value.should == "text/plain"
    end

    it "sets Content-Length to body bytesize" do
      cl = request.headers_by_key("content-length").first
      cl.should_not be_nil
      cl.value.to_i.should == "hello world".bytesize
    end

    it "round-trips body bytesize through serialization" do
      reparsed = Message.parse(request.to_sip_string)
      reparsed.headers_by_key("content-length").first.value.to_i.should == reparsed.body.bytesize
    end

    it "round-trips through serialization and parse" do
      parsed = Message.parse(request.to_sip_string)

      parsed.should be_an_instance_of(SIPRequest)
      parsed.method.should == "MESSAGE"
      parsed.body.should == "hello world"
      parsed.headers_by_key("content-type").first.value.should == "text/plain"
    end

    it "rejects multiline header values without rejecting multiline bodies" do
      expect do
        MessageHelper.build_message(
          "sip:bob@example.com",
          :body => "hello\nworld",
          :from => "<sip:alice@example.com>;tag=a1",
          :to => "<sip:bob@example.com>",
          :call_id => "msg@example.com",
          :cseq => 42,
          :content_type => "text/plain\n charset=utf-8"
        )
      end.to raise_error(ArgumentError, /line break/)
    end

    it "keeps explicit Content-Type when provided" do
      explicit = MessageHelper.build_message(
        "sip:bob@example.com",
        :body => '{"msg":"hi"}',
        :from => "<sip:alice@example.com>;tag=a1",
        :to => "<sip:bob@example.com>",
        :call_id => "msg-124@example.com",
        :cseq => 43,
        :content_type => "application/json"
      )

      explicit.headers_by_key("content-type").first.value.should == "application/json"
    end

    it "supports empty body and sets Content-Length to zero" do
      empty = MessageHelper.build_message(
        "sip:bob@example.com",
        :body => "",
        :from => "<sip:alice@example.com>;tag=a1",
        :to => "<sip:bob@example.com>",
        :call_id => "msg-empty@example.com",
        :cseq => 44
      )

      empty.body.to_s.should == ""
      empty.headers_by_key("content-length").first.value.to_i.should == 0
    end

    it "handles UTF-8 body with correct bytesize" do
      body = "hello cafe ☕".encode("utf-8")
      utf8 = MessageHelper.build_message(
        "sip:bob@example.com",
        :body => body,
        :from => "<sip:alice@example.com>;tag=a1",
        :to => "<sip:bob@example.com>",
        :call_id => "msg-utf8@example.com",
        :cseq => 45
      )

      utf8.headers_by_key("content-length").first.value.to_i.should == body.bytesize
      Message.parse(utf8.to_sip_string).body.should == body
    end

    it "handles large body payloads" do
      big_body = "a" * 4096
      big = MessageHelper.build_message(
        "sip:bob@example.com",
        :body => big_body,
        :from => "<sip:alice@example.com>;tag=a1",
        :to => "<sip:bob@example.com>",
        :call_id => "msg-big@example.com",
        :cseq => 46
      )

      big.headers_by_key("content-length").first.value.to_i.should == 4096
      Message.parse(big.to_sip_string).body.length.should == 4096
    end

    it "accepts custom Max-Forwards value" do
      custom = MessageHelper.build_message(
        "sip:bob@example.com",
        :body => "ping",
        :from => "<sip:alice@example.com>;tag=a1",
        :to => "<sip:bob@example.com>",
        :call_id => "msg-mf@example.com",
        :cseq => 47,
        :max_forwards => 12
      )

      custom.headers_by_key("max-forwards").first.value.to_i.should == 12
    end

    it "allows omitted Via header" do
      novia = MessageHelper.build_message(
        "sip:bob@example.com",
        :body => "ping",
        :from => "<sip:alice@example.com>;tag=a1",
        :to => "<sip:bob@example.com>",
        :call_id => "msg-novia@example.com",
        :cseq => 48
      )

      novia.headers_by_key("via").should be_empty
    end

    it "appends additional headers when provided" do
      extra = Header.parse_line("X-Trace-ID: abc123")
      with_extra = MessageHelper.build_message(
        "sip:bob@example.com",
        :body => "ping",
        :from => "<sip:alice@example.com>;tag=a1",
        :to => "<sip:bob@example.com>",
        :call_id => "msg-extra@example.com",
        :cseq => 49,
        :additional_headers => [extra]
      )

      with_extra.headers_by_key("x-trace-id").first.value.should == "abc123"
    end

    it "supports alias .build" do
      via_alias = MessageHelper.build(
        "sip:bob@example.com",
        :body => "alias-call",
        :from => "<sip:alice@example.com>;tag=a1",
        :to => "<sip:bob@example.com>",
        :call_id => "msg-alias@example.com",
        :cseq => 50
      )

      via_alias.method.should == "MESSAGE"
      via_alias.body.should == "alias-call"
    end

    it "parses as strict MESSAGE request after serialization" do
      strict = Message.parse(request.to_sip_string, :strict => true)
      strict.message?.should == true
    end
  end

  describe "MESSAGE parsed_body defaults" do
    it "defaults parsed_body content type to text/plain when MESSAGE has no Content-Type" do
      raw = "MESSAGE sip:bob@example.com SIP/2.0\r\n" \
            "From: <sip:alice@example.com>;tag=a1\r\n" \
            "To: <sip:bob@example.com>\r\n" \
            "Call-ID: raw-msg-1@example.com\r\n" \
            "CSeq: 1 MESSAGE\r\n" \
            "Content-Length: 5\r\n\r\nhello"

      parsed = Message.parse(raw)
      parsed.parsed_body.content_type.to_s.should == "text/plain"
      parsed.parsed_body.content.should == "hello"
    end

    it "respects explicit Content-Type for parsed MESSAGE body" do
      raw = "MESSAGE sip:bob@example.com SIP/2.0\r\n" \
            "From: <sip:alice@example.com>;tag=a1\r\n" \
            "To: <sip:bob@example.com>\r\n" \
            "Call-ID: raw-msg-2@example.com\r\n" \
            "CSeq: 2 MESSAGE\r\n" \
            "Content-Type: application/json\r\n" \
            "Content-Length: 13\r\n\r\n{\"ok\":true}"

      parsed = Message.parse(raw)
      parsed.parsed_body.content_type.to_s.should == "application/json"
      parsed.parsed_body.content.should == '{"ok":true}'
    end
  end
end
