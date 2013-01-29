require 'spec_helper'

include RSIP::Message
include RSIP::Message::Header

describe RSIP::Message::Header::ParsedValue do

  it "can be built" do
    ParsedValue.new('test').should be_an_instance_of(RSIP::Message::Header::ParsedValue)
  end

  it "can be return sip_uris" do
    ParsedValue.new('sip:wtf@1.2.3.4;abc=123').to_sip_uris.should be_an_instance_of(Array)
  end
end
