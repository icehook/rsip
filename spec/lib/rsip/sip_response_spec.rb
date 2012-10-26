require 'spec_helper'

describe RSIP::SIPResponse do
  it "can be built" do
    h = Parser.parse_message(Message.new(REDIRECT))
    SIPResponse.build(h['response']).should be_an_instance_of(SIPResponse)
  end
end
