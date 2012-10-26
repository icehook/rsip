require 'spec_helper'

include RSIP::Message

describe RSIP::Message do
  it "should throw SIPError when message type not found" do
    lambda { Message.parse('testing') }.should raise_error(SIPError)
  end

  it "should parse an INVITE and return a SIPRequest instance" do
    Message.parse(INVITE).should be_an_instance_of SIPRequest
  end

  it "should parse a REDIRECT and return a SIPResponse instance" do
    Message.parse(REDIRECT).should be_an_instance_of SIPResponse
  end

  it "should parse a INVITE_WITH_COMPACT_HEADERS and return a SIPRequest instance" do
    Message.parse(INVITE_WITH_COMPACT_HEADERS).should be_an_instance_of SIPRequest
  end

  it "should parse a INVITE_WITH_COMPACT_HEADERS and set headers to format=compact" do
    sr = Message.parse(INVITE_WITH_COMPACT_HEADERS)
    to_header = sr.headers_by_key('to')[0]
    to_header.serialize[0].should == 't'
  end
end
