require "spec_helper"

include RSIP::Message
include RSIP::Message::Header

describe RSIP::Message::Header::ParsedValue do
  it "can be built" do
    ParsedValue.new("test").should be_an_instance_of(RSIP::Message::Header::ParsedValue)
  end

  it "can be return sip_uris" do
    ParsedValue.new("sip:wtf@1.2.3.4;abc=123").to_sip_uris.should be_an_instance_of(Array)
  end

  it "returns an empty array when object is nil" do
    ParsedValue.new(nil).to_sip_uris.should == []
  end

  it "filters non-sip-uri values when object is an array" do
    uris = ParsedValue.new(["sip:a@1.2.3.4", "not-a-uri", nil]).to_sip_uris

    uris.length.should == 1
    uris.first.should be_an_instance_of(RSIP::Message::SIPURI)
  end

  it "supports typed parsed values for Allow header token list" do
    header = Header.parse_line("Allow: INVITE, ACK, CANCEL")
    parsed = header.parsed_value

    parsed.object.should == %w(INVITE ACK CANCEL)
  end

  it "supports typed parsed values for Expires header" do
    header = Header.parse_line("Expires: 120")
    parsed = header.parsed_value

    parsed.object.should == 120
  end

  it "supports typed parsed values for Supported header token list" do
    header = Header.parse_line("k: timer, replaces, 100rel")
    parsed = header.parsed_value

    parsed.object.should == %w(timer replaces 100rel)
  end
end
