require "spec_helper"

include RSIP::Message

describe RSIP::Message::SIPResponse do
  it "can be built" do
    sip_response = Message.parse REDIRECT
    sr = SIPResponse.build(sip_response.version,
                           sip_response.status,
                           sip_response.headers)
    sr.should be_an_instance_of(SIPResponse)
  end

  it "can be built with compact headers" do
    sip_request = Message.parse(INVITE_WITH_COMPACT_HEADERS)
    sr = sip_request.build_sip_response(300)
    sr.should be_an_instance_of(SIPResponse)
    sr.init_headers_map
    to_header = sr.headers_by_key("to")[0]
    to_header.serialize[0].should == "t"
  end

  it "detects MESSAGE response via cseq_method" do
    raw = "SIP/2.0 200 OK\r\n" \
          "CSeq: 1 MESSAGE\r\n" \
          "Content-Length: 0\r\n\r\n"
    resp = Message.parse(raw)
    expect(resp.cseq_method).to eq("MESSAGE")
    expect(resp.message?).to be(true)
  end

  it "returns nil for cseq_method when CSeq is absent" do
    raw = "SIP/2.0 200 OK\r\n\r\n"
    resp = Message.parse(raw)
    expect(resp.cseq_method).to be_nil
    expect(resp.message?).to be(false)
  end

  it "detects INVITE response via cseq_method" do
    raw = "SIP/2.0 200 OK\r\n" \
          "CSeq: 1 INVITE\r\n" \
          "Content-Length: 0\r\n\r\n"
    resp = Message.parse(raw)
    expect(resp.cseq_method).to eq("INVITE")
    expect(resp.message?).to be(false)
  end
end
