require 'spec_helper'

include RSIP::Message

describe RSIP::Message::Parser do
  it "can parse sip and returns a Hash" do
    r = Parser.parse_message Message.new(INVITE)
    r.should be_an_instance_of(Hash)
  end

  it "can parse an INVITE" do
    r = Parser.parse_message Message.new(INVITE)
    r.should be_an_instance_of(Hash)
  end

  it "can parse an REDIRECT" do
    r = Parser.parse_message Message.new(REDIRECT)
    r.should be_an_instance_of(Hash)
  end
end
