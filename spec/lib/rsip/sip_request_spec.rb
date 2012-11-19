require 'spec_helper'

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
    sip_request.method.should == 'INVITE'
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
    sip_request.call_id.should == '8052373-3546475198-453386@ny75_msc1.example.net'
  end

  it "can serialize as json" do
    sip_request = Message.parse(INVITE)
    sip_request.to_json.should be_an_instance_of(String)
  end

  it "can instantiate from json" do
    sip_request = Message.parse(INVITE)
    SIPRequest.from_json(sip_request.to_json).should be_an_instance_of(SIPRequest)
  end

  it "can build sip_response" do
    sip_request = Message.parse(INVITE)
    sr = sip_request.build_sip_response(503)
    sr.should be_an_instance_of(SIPResponse)
  end

  it "can build sip_response with_additional headers" do
    key = "Additional-Header"
    header = RSIP::Message::Header::GenericHeader.new(key, "additional header")
    sip_request = Message.parse(INVITE)
    sr = sip_request.build_sip_response(503, [header])
    headers = sr.headers_by_key key
    headers.length.should == 1
    sr.should be_an_instance_of(SIPResponse)
  end
end
