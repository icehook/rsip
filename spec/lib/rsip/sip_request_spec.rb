require "spec_helper"

include RSIP::Message

describe RSIP::Message::SIPRequest do
  it "can be instantiated" do
    SIPRequest.new(nil, nil, nil).should be_an_instance_of(SIPRequest)
  end

  it "can be instantiated from message" do
    sip_request = Message.parse(INVITE)
    sip_request.should be_an_instance_of(SIPRequest)
  end

  it "can return method" do
    sip_request = Message.parse(INVITE)
    sip_request.method.should == "INVITE"
  end

  it "can return request_uri" do
    sip_request = Message.parse(INVITE)
    sip_request.request_uri.should be_an_instance_of(SIPURI)
  end

  it "can return dialcode" do
    sip_request = Message.parse(INVITE)
    sip_request.dialcode.should == "50246380762"
  end

  it "can return ani" do
    sip_request = Message.parse(INVITE)
    sip_request.ani.should == "4783979336"
  end

  it "can return rn" do
    sip_request = Message.parse(INVITE)
    sip_request.rn.should == "2123334545"
  end

  it "can return call_id" do
    sip_request = Message.parse(INVITE)
    sip_request.call_id.should == "8052373-3546475198-453386@ny75_msc1.example.net"
  end

  it "can serialize and deserialize" do
    sip_request = Message.parse(INVITE)
    d = Marshal.dump(sip_request)
    Marshal.load(d).should be_an_instance_of(SIPRequest)
  end

  it "can build sip_response" do
    sip_request = Message.parse(INVITE)
    sr = sip_request.build_sip_response(503)
    sr.should be_an_instance_of(SIPResponse)
  end

  it "omits request-only Max-Forwards from built responses" do
    sr = Message.parse(INVITE).build_sip_response(200)

    sr.headers_by_key("max-forwards").should be_empty
    %w[via from to call-id cseq].each { |key| sr.headers_by_key(key).should_not be_empty }
  end

  it "can build sip_response with_additional headers" do
    key = "Additional-Header"
    header = RSIP::Message::Header::GenericHeader.new(key, "additional header")
    sip_request = Message.parse(INVITE)
    sr = sip_request.build_sip_response(503, [header])
    sr.init_headers_map
    headers = sr.headers_by_key key
    headers.length.should
    sr.should be_an_instance_of(SIPResponse)
  end

  # ===== Predicate Methods =====
  describe "predicate methods" do
    def parse_request(method_name, uri = "sip:user@example.com")
      Message.parse("#{method_name} #{uri} SIP/2.0\r\nContent-Length: 0\r\n\r\n")
    end

    it "returns true for invite? on INVITE request" do
      parse_request("INVITE").invite?.should be true
    end

    it "returns false for bye? on INVITE request" do
      parse_request("INVITE").bye?.should be false
    end

    Parser::STRICT_REQUEST_METHODS.each do |m|
      it "returns true for #{m.downcase}? on #{m} request" do
        parse_request(m).send("#{m.downcase}?").should be true
      end
    end
  end

  # ===== invite_target =====
  describe "#invite_target" do
    it "returns the request_uri for INVITE" do
      sip_request = Message.parse(INVITE)
      sip_request.invite_target.should be_an_instance_of(SIPURI)
      sip_request.invite_target.full.should == sip_request.request_uri.full
    end

    it "returns nil for non-INVITE requests" do
      msg = "BYE sip:user@example.com SIP/2.0\r\nContent-Length: 0\r\n\r\n"
      sip_request = Message.parse(msg)
      sip_request.invite_target.should be_nil
    end
  end

  # ===== transaction_id =====
  describe "#transaction_id" do
    it "returns branch:method for a request with a Via branch parameter" do
      sip_request = Message.parse(INVITE)
      tid = sip_request.transaction_id
      tid.should_not be_nil
      tid.should include("z9hG4bK159566b75ce3a1f457f23fc65f07d073")
      tid.should end_with(":INVITE")
    end

    it "returns nil when Via header is absent" do
      msg = "INVITE sip:user@example.com SIP/2.0\r\nContent-Length: 0\r\n\r\n"
      sip_request = Message.parse(msg)
      sip_request.transaction_id.should be_nil
    end

    it "returns nil when branch parameter is absent from Via" do
      msg = "INVITE sip:user@example.com SIP/2.0\r\nVia: SIP/2.0/UDP 10.0.0.1:5060\r\nContent-Length: 0\r\n\r\n"
      sip_request = Message.parse(msg)
      sip_request.transaction_id.should be_nil
    end

    it "includes the correct method in the transaction_id" do
      msg = "BYE sip:user@example.com SIP/2.0\r\nVia: SIP/2.0/UDP 10.0.0.1:5060;branch=z9hG4bKabc123\r\nContent-Length: 0\r\n\r\n"
      sip_request = Message.parse(msg)
      sip_request.transaction_id.should == "z9hG4bKabc123:BYE"
    end
  end
end
