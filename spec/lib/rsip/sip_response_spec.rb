require 'spec_helper'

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
    to_header = sr.headers_by_key('to')[0]
    to_header.serialize[0].should == 't'
  end
end
