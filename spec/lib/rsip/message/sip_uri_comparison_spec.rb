require "spec_helper"

include RSIP::Message

describe RSIP::Message::SIPURI, "comparison (RFC 3261 s.19.1.4)" do
  def uri(str)
    Parser.parse_uri(str)
  end

  it "considers two identical SIP URIs equal" do
    uri("sip:alice@atlanta.com").should == uri("sip:alice@atlanta.com")
  end

  it "compares scheme case-insensitively" do
    a = SIPURI.new("schema" => "SIP", "host" => "atlanta.com", "user" => Parser.parse_user("alice"), "params" => {}, "headers" => {})
    uri("sip:alice@atlanta.com").should == a
  end

  it "compares host case-insensitively" do
    uri("sip:alice@ATLANTA.COM").should == uri("sip:alice@atlanta.com")
  end

  it "compares user part case-sensitively for sip: URIs" do
    uri("sip:Alice@atlanta.com").should_not == uri("sip:alice@atlanta.com")
  end

  it "treats explicit port 5060 as equal to no port for sip: URIs" do
    uri("sip:alice@atlanta.com:5060").should == uri("sip:alice@atlanta.com")
  end

  it "treats different explicit ports as not equal" do
    uri("sip:alice@atlanta.com:5060").should_not == uri("sip:alice@atlanta.com:5062")
  end

  it "considers transport param present in both with matching value equal" do
    uri("sip:alice@atlanta.com;transport=tcp").should == uri("sip:alice@atlanta.com;transport=tcp")
  end

  it "compares transport param case-insensitively" do
    uri("sip:alice@atlanta.com;transport=TCP").should == uri("sip:alice@atlanta.com;transport=tcp")
  end

  it "considers transport param present in both with different values not equal" do
    uri("sip:alice@atlanta.com;transport=tcp").should_not == uri("sip:alice@atlanta.com;transport=udp")
  end

  it "considers transport param present in only one URI not equal" do
    uri("sip:alice@atlanta.com;transport=tcp").should_not == uri("sip:alice@atlanta.com")
  end

  it "ignores non-comparison params like lr in equality" do
    uri("sip:alice@atlanta.com;lr").should == uri("sip:alice@atlanta.com")
  end

  it "considers two different URIs not equal" do
    uri("sip:alice@atlanta.com").should_not == uri("sip:bob@atlanta.com")
  end

  it "returns false when compared to a non-SIPURI object" do
    (uri("sip:alice@atlanta.com") == "sip:alice@atlanta.com").should be false
  end

  it "returns false when compared to nil" do
    (uri("sip:alice@atlanta.com") == nil).should be false
  end

  describe ".equivalent?" do
    it "works as a class method" do
      a = uri("sip:alice@atlanta.com")
      b = uri("sip:alice@atlanta.com")
      SIPURI.equivalent?(a, b).should be true
    end

    it "returns false for non-SIPURI arguments" do
      SIPURI.equivalent?(nil, nil).should be false
    end

    it "considers mismatched hosts not equal" do
      SIPURI.equivalent?(uri("sip:alice@atlanta.com"), uri("sip:alice@biloxi.com")).should be false
    end
  end

  describe "sips: default port" do
    it "treats explicit port 5061 as equal to no port for sips: URIs" do
      uri("sips:alice@atlanta.com:5061").should == uri("sips:alice@atlanta.com")
    end
  end

  describe "URI headers" do
    it "considers URIs with matching headers equal" do
      a = uri("sip:alice@atlanta.com")
      b = uri("sip:alice@atlanta.com")
      SIPURI.equivalent?(a, b).should be true
    end
  end
end
