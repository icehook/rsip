require "spec_helper"

include RSIP::Message

describe RSIP::Message::ReferHelper do
  let(:refer) do
    ReferHelper.build_refer(
      "sip:bob@example.com",
      :refer_to_uri => "sip:carol@example.com",
      :from => "<sip:alice@example.com>;tag=a1",
      :to => "<sip:bob@example.com>;tag=b1",
      :call_id => "refer-test@example.com",
      :cseq => 3,
      :via => "SIP/2.0/UDP 192.0.2.10:5060;branch=z9hG4bK-ref1"
    )
  end

  describe ".build_refer" do
    it "returns a SIPRequest" do
      refer.should be_an_instance_of(SIPRequest)
    end

    it "uses REFER as the method" do
      refer.method.should == "REFER"
    end

    it "includes Refer-To header with the transfer target URI" do
      rt = refer.headers_by_key("refer-to").first
      rt.should_not be_nil
      rt.value.should include("sip:carol@example.com")
    end

    it "keeps From header value" do
      refer.headers_by_key("from").first.value.should include("sip:alice@example.com")
    end

    it "keeps To header value" do
      refer.headers_by_key("to").first.value.should include("sip:bob@example.com")
    end

    it "keeps Call-ID" do
      refer.headers_by_key("call-id").first.value.should == "refer-test@example.com"
    end

    it "sets CSeq with REFER method token" do
      refer.headers_by_key("cseq").first.value.should == "3 REFER"
    end

    it "includes Via header when provided" do
      refer.headers_by_key("via").first.value.should include("branch=z9hG4bK-ref1")
    end

    it "sets Content-Length to zero" do
      refer.headers_by_key("content-length").first.value.to_i.should == 0
    end

    it "defaults Max-Forwards to 70" do
      refer.headers_by_key("max-forwards").first.value.to_i.should == 70
    end

    it "round-trips through serialization and parse" do
      reparsed = RSIP::Message.parse(refer.to_sip_string)
      reparsed.method.should == "REFER"
      reparsed.headers_by_key("refer-to").first.value.should include("sip:carol@example.com")
    end

    it "appends additional headers when provided" do
      extra = Header.parse_line("Replaces: call1@host;to-tag=t1;from-tag=f1")
      with_extra = ReferHelper.build_refer(
        "sip:bob@example.com",
        :refer_to_uri => "sip:carol@example.com",
        :from => "<sip:alice@example.com>;tag=a1",
        :to => "<sip:bob@example.com>;tag=b1",
        :call_id => "refer-extra@example.com",
        :cseq => 4,
        :additional_headers => [extra]
      )
      with_extra.headers_by_key("replaces").first.value.should include("call1@host")
    end
  end

  describe ".refer_target" do
    it "returns the Refer-To URI string" do
      ReferHelper.refer_target(refer).should == "sip:carol@example.com"
    end

    it "returns nil when no Refer-To header is present" do
      raw = "INVITE sip:bob@example.com SIP/2.0\r\n" \
            "From: <sip:alice@example.com>;tag=a1\r\n" \
            "To: <sip:bob@example.com>\r\n" \
            "Call-ID: x@example.com\r\n" \
            "CSeq: 1 INVITE\r\n" \
            "Content-Length: 0\r\n\r\n"
      invite = RSIP::Message.parse(raw)
      ReferHelper.refer_target(invite).should be_nil
    end
  end

  describe ".refer_request?" do
    it "returns true for a REFER request" do
      ReferHelper.refer_request?(refer).should == true
    end

    it "returns false for a non-REFER request" do
      raw = "INVITE sip:bob@example.com SIP/2.0\r\n" \
            "From: <sip:alice@example.com>;tag=a1\r\n" \
            "To: <sip:bob@example.com>\r\n" \
            "Call-ID: x@example.com\r\n" \
            "CSeq: 1 INVITE\r\n" \
            "Content-Length: 0\r\n\r\n"
      invite = RSIP::Message.parse(raw)
      ReferHelper.refer_request?(invite).should == false
    end
  end
end
