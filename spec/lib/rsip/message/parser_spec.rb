require 'spec_helper'

include RSIP::Message

describe RSIP::Message::Parser do

  it "can parse a sip uri" do
    RSIP::Message::Parser.parse_uri('sip:npanxxxxxx@host:5060;user=phone').should be_an_instance_of SIPURI
  end

  it "can parse a encoded sip uri" do
    sip_uri = RSIP::Message::Parser.parse_uri('sip:prefix%23npanxxxxxx@host:5060;user=phone')
    sip_uri.user.should be_an_instance_of RSIP::Message::SIPURI::SIPUser
    sip_uri.user.user.should == 'prefix#npanxxxxxx'
    sip_uri.user.prefix.should == 'prefix#'
  end

  it "can parse a non-utf-8 string" do
    sip_uri = RSIP::Message::Parser.parse_uri("sip:%a7npanxxxxxx@host:5060;user=phone")
    sip_uri.should be_an_instance_of SIPURI
  end

  it "can parse a tel uri" do
    sip_uri = RSIP::Message::Parser.parse_uri('tel:+16462847655;rn=+19179910000;spid=6006;npdi')
    sip_uri.should be_an_instance_of SIPURI
  end

  it "can parse AOR enclosed by <>" do
    sip_uri = RSIP::Message::Parser.parse_uri_from_address_of_record('<sip:5136669999;tgrp=257;trunk-context=local@172.18.0.11:3500;user=phone>')
    sip_uri.should be_an_instance_of String
    sip_uri.should eq('sip:5136669999;tgrp=257;trunk-context=local@172.18.0.11:3500;user=phone')
  end

  it "can parse AOR not enclosed by <>" do
    sip_uri = RSIP::Message::Parser.parse_uri_from_address_of_record('sip:5136669999;tgrp=257;trunk-context=local@172.18.0.11:3500;user=phone')
    sip_uri.should be_an_instance_of String
    sip_uri.should eq('sip:5136669999;tgrp=257;trunk-context=local@172.18.0.11:3500;user=phone')
  end

end
