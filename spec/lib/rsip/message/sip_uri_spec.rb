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
    ['::1', '127.0.0.1', 'fe80::1%lo0'].include?(SIPURI.new('host' => 'localhost').host_as_ip).should be_true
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

  it "can parse_full!" do
    sip_uri = SIPURI.new(:full => 'sip:999#50246380762@cp108.routengn.net;otg=3;npdi=yes;rn=2123334545')
    sip_uri.should be_an_instance_of(SIPURI)
    sip_uri.parse_full!
    sip_uri.should be_an_instance_of(SIPURI)
    sip_uri.host.should == 'cp108.routengn.net'
    sip_uri.full.should == 'sip:999#50246380762@cp108.routengn.net;otg=3;npdi=yes;rn=2123334545'
  end

  it "can uri_encode" do
    sip_uri = SIPURI.new(:full => 'sip:999#50246380762@cp108.routengn.net;otg=3;npdi=yes;rn=2123334545')
    s = sip_uri.uri_encode
    s.should == 'sip:999%2350246380762@cp108.routengn.net;otg=3;npdi=yes;rn=2123334545'
  end

  it "can regenerate" do
    sip_uri = Parser.parse_uri('sip:999#50246380762@cp108.routengn.net;otg=3;npdi;rn=2123334545')
    sip_uri.should be_an_instance_of(SIPURI)
    sip_uri.params['npdi'].should be_nil
    sip_uri.npdi?.should == true
    new_sip_uri = sip_uri.regenerate
    new_sip_uri.full.should == 'sip:999#50246380762@cp108.routengn.net;otg=3;npdi;rn=2123334545'

    sip_uri = Parser.parse_uri('sip:999#50246380762@cp108.routengn.net;otg=3;npdi=yes;rn=2123334545')
    sip_uri.should be_an_instance_of(SIPURI)
    sip_uri.user.full.should == '999#50246380762'
    sip_uri.params['npdi'].should == 'yes'

    new_sip_uri = sip_uri.regenerate(:user => {:user => '777999#50246380763'}, :params => {'ref' => '789'})
    new_sip_uri.should be_an_instance_of(SIPURI)
    new_sip_uri.full.should == 'sip:777999#50246380763@cp108.routengn.net;ref=789'

    new_sip_uri = sip_uri.regenerate(:user => {:user => '777999#50246380763', :params => {'xyz' => 'doodoo'}}, :merge_params => {'ref' => '789'})
    new_sip_uri.should be_an_instance_of(SIPURI)
    new_sip_uri.full.should == 'sip:777999#50246380763;xyz=doodoo@cp108.routengn.net;otg=3;npdi=yes;rn=2123334545;ref=789'

    new_sip_uri = sip_uri.regenerate(:merge_params => {'ref' => '789'}, :blacklisted_params => ['otg', 'npdi'])
    new_sip_uri.should be_an_instance_of(SIPURI)
    new_sip_uri.full.should == 'sip:999#50246380762@cp108.routengn.net;rn=2123334545;ref=789'

    sip_uri = Parser.parse_uri('sip:999#50246380762;npdi=yes;rn=2123334545@cp108.routengn.net;otg=3')
    new_sip_uri = sip_uri.regenerate(:merge_params => {'ref' => '789'})
    new_sip_uri.should be_an_instance_of(SIPURI)
    new_sip_uri.full.should == 'sip:999#50246380762;npdi=yes;rn=2123334545@cp108.routengn.net;otg=3;ref=789'
  end

  context 'SIPUser' do

    it "can be built" do
      SIPURI::SIPUser.new({}).should be_an_instance_of(SIPURI::SIPUser)
    end

    it "can regenerate" do
      sip_user = Parser.parse_user('999#50246380762;abc=123;def=918')
      sip_user.should be_an_instance_of(SIPURI::SIPUser)
      sip_user.user.should == '999#50246380762'
      sip_user.params['abc'].should == '123'

      new_sip_user = sip_user.regenerate(:user => '777999#50246380763', :params => {'ref' => '789'})
      new_sip_user.should be_an_instance_of(SIPURI::SIPUser)
      new_sip_user.full.should == '777999#50246380763;ref=789'

      new_sip_user = sip_user.regenerate(:user => '777999#50246380763', :merge_params => {'ref' => '789'})
      new_sip_user.should be_an_instance_of(SIPURI::SIPUser)
      new_sip_user.full.should == '777999#50246380763;abc=123;def=918;ref=789'

      new_sip_user = sip_user.regenerate(:user => '777999#50246380763', :merge_params => {'ref' => '789'}, :blacklisted_params => ['abc'])
      new_sip_user.should be_an_instance_of(SIPURI::SIPUser)
      new_sip_user.full.should == '777999#50246380763;def=918;ref=789'
    end

  end

end
