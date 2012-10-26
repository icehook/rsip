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


end
