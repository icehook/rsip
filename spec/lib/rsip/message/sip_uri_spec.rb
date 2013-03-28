require 'spec_helper'

include RSIP::Message

describe RSIP::Message::SIPURI do
  it "can be built" do
    SIPURI.new({}).should be_an_instance_of(SIPURI)
  end

  it "can be built" do
    SIPURI.new({}).should be_an_instance_of(SIPURI)
  end

  it "can convert host to fqdn" do
    SIPURI.new('host' => '127.0.0.1').host_as_fqdn.should =~ /localhost/
    SIPURI.new('host' => 'localhost').host_as_fqdn.should =~ /localhost/
  end

  it "can convert host to ip" do
    ['::1', '127.0.0.1'].include?(SIPURI.new('host' => '127.0.0.1').host_as_ip).should be_true
    ['::1', '127.0.0.1'].include?(SIPURI.new('host' => 'localhost').host_as_ip).should be_true
  end

  it "can return user prefix" do
    SIPURI.new({'user' => Parser.parse_user('222#2123334444')}).user.prefix.should == '222#'
    SIPURI.new({'user' => Parser.parse_user('2b2a2!2123334444')}).user.prefix(/^(\w+\!).*$/).should == '2b2a2!'
  end

  it "can return user prefix" do
    SIPURI.new({'user' => Parser.parse_user('222#2123334444')}).user.dialcode.should == '2123334444'
  end

  it "can return user npdi" do
    SIPURI.new({'user' => Parser.parse_user('222#2123334444;npdi=yes')}).user.npdi.should == 'yes'
    SIPURI.new({'user' => Parser.parse_user('222#2123334444;npdi=no')}).user.npdi.should == 'no'
  end

  it "can return user npdi?" do
    SIPURI.new({'user' => Parser.parse_user('222#2123334444;npdi=yes')}).user.npdi?.should be_true
    SIPURI.new({'user' => Parser.parse_user('222#2123334444;npdi=no')}).user.npdi?.should be_false
    SIPURI.new({'user' => Parser.parse_user('222#2123334444')}).user.npdi?.should be_false
  end

  it "can return user rn" do
    SIPURI.new({'user' => Parser.parse_user('222#2123334444;npdi=yes;rn=+12123332222')}).user.rn == '+12123332222'
    SIPURI.new({'user' => Parser.parse_user('222#2123334444;npdi=yes;rn=+12123332222')}).user.rn(/([\s\-\+a-zA-Z0-9]*)$/) == '2123332222'
  end

  context "without uri enclosures" do
    it "can parse_full!" do
      sip_uri = SIPURI.new(:full => 'sip:999#50246380762@cp108.routengn.net;otg=3;npdi=yes;rn=2123334545')
      sip_uri.should be_an_instance_of(SIPURI)
      sip_uri.parse_full!
      sip_uri.should be_an_instance_of(SIPURI)
      sip_uri.host.should == 'cp108.routengn.net'
      sip_uri.full.should == 'sip:999#50246380762@cp108.routengn.net;otg=3;npdi=yes;rn=2123334545'
    end
  end

  context "with uri enclosures" do
    it "can parse_full!" do
      sip_uri = SIPURI.new(:full => '<sip:999#50246380762@cp108.routengn.net;otg=3;npdi=yes;rn=2123334545>')
      sip_uri.should be_an_instance_of(SIPURI)
      sip_uri.parse_full!
      sip_uri.should be_an_instance_of(SIPURI)
      sip_uri.host.should == 'cp108.routengn.net'
      sip_uri.full.should == '<sip:999#50246380762@cp108.routengn.net;otg=3;npdi=yes;rn=2123334545>'
    end
  end

end
