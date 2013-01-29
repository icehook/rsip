require 'spec_helper'

include RSIP::Message

describe RSIP::Message::SIPRequest do

  it "can be built" do
    RSIP::Message::SIPRequest.new('', {}, []).should be_an_instance_of(RSIP::Message::SIPRequest)
  end

  it "can return headers by key" do
    sip_request = Message.parse(INVITE)
    sip_request.headers_by_key('contact').length.should == 2
    sip_request.headers_by_key('from').length.should == 1
  end

  it "can return sip_uris by key" do
    sip_request = Message.parse(INVITE)
    sip_request.sip_uris_by_key('from').length.should == 1
    contacts = sip_request.sip_uris_by_key('contact')
    contacts.length.should == 2
    contacts.each { |c| c.should be_an_instance_of(RSIP::Message::SIPURI) }
  end

end
