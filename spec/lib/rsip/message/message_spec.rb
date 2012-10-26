require 'spec_helper'

include RSIP::Message

describe RSIP::Message::Message do
  it "can be instantiated" do
    Message.new('testing').should be_an_instance_of(Message)
  end

  it "should throw SIPError when message type not found" do
    lambda { Message.new('testing').parse }.should raise_error(SIPError)
  end

  it "should parse an INVITE and return a SIPRequest instance" do
    Message.new(INVITE).parse.should be_an_instance_of SIPRequest
  end

  it "should parse a REDIRECT and return a SIPResponse instance" do
    Message.new(REDIRECT).parse.should be_an_instance_of SIPResponse
  end
end
