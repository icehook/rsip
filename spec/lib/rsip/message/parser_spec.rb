require "spec_helper"

include RSIP::Message

describe RSIP::Message::Parser do
  def build_request_line(method, uri = "sip:user@example.com", version = "2.0")
    "#{method} #{uri} SIP/#{version}"
  end

  def build_response_line(status, reason = "", version = "2.0")
    reason = reason.to_s
    "SIP/#{version} #{status} #{reason}".strip
  end

  shared_examples "a parsable response line" do |status, reason|
    it "parses #{status} #{reason}" do
      parsed = RSIP::Message::Parser.parse_response_line(build_response_line(status, reason))

      parsed.should_not be_nil
      parsed[:version].should == "2.0"
      parsed[:status].should == status.to_s
      parsed[:reason].should == reason
    end
  end

  it "can parse a sip uri" do
    RSIP::Message::Parser.parse_uri("sip:npanxxxxxx@host:5060;user=phone").should be_an_instance_of SIPURI
  end

  it "can parse a encoded sip uri" do
    sip_uri = RSIP::Message::Parser.parse_uri("sip:prefix%23npanxxxxxx@host:5060;user=phone")
    sip_uri.user.should be_an_instance_of RSIP::Message::SIPURI::SIPUser
    sip_uri.user.user.should
    sip_uri.user.prefix.should == "prefix#"
  end

  it "does not mutate the original uri string" do
    uri = "sip:prefix%23npanxxxxxx@host:5060;user=phone"

    RSIP::Message::Parser.parse_uri(uri)

    uri.should eq("sip:prefix%23npanxxxxxx@host:5060;user=phone")
  end

  it "can parse a non-utf-8 string" do
    sip_uri = RSIP::Message::Parser.parse_uri("sip:%a7npanxxxxxx@host:5060;user=phone")
    sip_uri.should be_an_instance_of SIPURI
  end

  it "can parse a tel uri" do
    sip_uri = RSIP::Message::Parser.parse_uri("tel:+16462847655;rn=+19179910000;spid=6006;npdi")
    sip_uri.should be_a_kind_of SIPURI
    sip_uri.should be_an_instance_of RSIP::Message::TelURI
  end

  it "can parse AOR enclosed by <>" do
    sip_uri = RSIP::Message::Parser.parse_uri_from_address_of_record("<sip:5136669999;tgrp=257;trunk-context=local@172.18.0.11:3500;user=phone>")
    sip_uri.should be_an_instance_of String
    sip_uri.should eq("sip:5136669999;tgrp=257;trunk-context=local@172.18.0.11:3500;user=phone")
  end

  it "does not mutate the original AOR string" do
    aor = "<sip:5136669999;tgrp=257;trunk-context=local@172.18.0.11:3500;user=phone>"

    RSIP::Message::Parser.parse_uri_from_address_of_record(aor)

    aor.should eq("<sip:5136669999;tgrp=257;trunk-context=local@172.18.0.11:3500;user=phone>")
  end

  it "can parse AOR not enclosed by <>" do
    sip_uri = RSIP::Message::Parser.parse_uri_from_address_of_record("sip:5136669999;tgrp=257;trunk-context=local@172.18.0.11:3500;user=phone")
    sip_uri.should be_an_instance_of String
    sip_uri.should eq("sip:5136669999;tgrp=257;trunk-context=local@172.18.0.11:3500;user=phone")
  end

  it "parses canonical request methods" do
    methods = %w(INVITE ACK BYE CANCEL REGISTER OPTIONS PRACK NOTIFY MESSAGE)

    methods.each do |method|
      parsed = RSIP::Message::Parser.parse_request_line(build_request_line(method))
      parsed.should_not be_nil
      parsed[:method].should == method
      parsed[:version].should == "2.0"
      parsed[:uri].should be_an_instance_of SIPURI
    end
  end

  it "accepts extension request methods in lenient mode" do
    parsed = RSIP::Message::Parser.parse_request_line(build_request_line("FOOBAR"))

    parsed.should_not be_nil
    parsed[:method].should == "FOOBAR"
  end

  include_examples "a parsable response line", 100, "Trying"
  include_examples "a parsable response line", 180, "Ringing"
  include_examples "a parsable response line", 200, "OK"
  include_examples "a parsable response line", 302, "Moved Temporarily"
  include_examples "a parsable response line", 404, "Not Found"
  include_examples "a parsable response line", 486, "Busy Here"
  include_examples "a parsable response line", 503, "Service Unavailable"
  include_examples "a parsable response line", 603, "Declined"

  it "returns nil for malformed request lines" do
    RSIP::Message::Parser.parse_request_line("INVITE sip:user@example.com").should be_nil
    RSIP::Message::Parser.parse_request_line("INVITE SIP/2.0").should be_nil
    RSIP::Message::Parser.parse_request_line("sip:user@example.com SIP/2.0").should be_nil
  end

  it "returns nil for malformed response lines" do
    RSIP::Message::Parser.parse_response_line("SIP/2.0 abc Bad").should be_nil
    RSIP::Message::Parser.parse_response_line("SIP/2.0").should be_nil
    RSIP::Message::Parser.parse_response_line("404 Not Found").should be_nil
  end

  it "retains RFC URI params in params hash" do
    uri = RSIP::Message::Parser.parse_uri("sip:user@example.com;transport=tcp;maddr=proxy.example.com;ttl=15;user=phone;method=REGISTER;lr")

    uri.should be_an_instance_of SIPURI
    uri.params["transport"].should == "tcp"
    uri.params["maddr"].should == "proxy.example.com"
    uri.params["ttl"].should == "15"
    uri.params["user"].should == "phone"
    uri.params["method"].should == "REGISTER"
    uri.params.has_key?("lr").should == true
  end

  it "splits URI components before decoding escaped delimiters" do
    raw = "sip:sales%3Bwest%40desk;region=west%3Beast:pa%3Ass%40word@example.com;tag=one%3Btwo%3Fthree?subject=a%26b%3Dc&priority=high"
    uri = RSIP::Message::Parser.parse_uri(raw)

    uri.user.user.should == "sales;west@desk"
    uri.user.params.should == { "region" => "west;east" }
    uri.password.should == "pa:ss@word"
    uri.host.should == "example.com"
    uri.params.should == { "tag" => "one;two?three" }
    uri.headers.should == { "subject" => "a&b=c", "priority" => "high" }
  end

  it "keeps escaped tel delimiters in the phone number and params" do
    uri = RSIP::Message::Parser.parse_uri("tel:555%3B1234;phone-context=%2B1;label=a%3Db")

    uri.phone_number.should == "555;1234"
    uri.phone_context.should == "+1"
    uri.params["label"].should == "a=b"
  end

  it "rejects malformed percent escapes without leaking a URI decoder error" do
    ["sip:alice%@example.com", "sip:alice%G0@example.com", "tel:555;label=%A"].each do |target|
      RSIP::Message::Parser.parse_uri(target).should be_nil
      lambda { RSIP::Message::Parser.parse_uri(target, :strict => true) }.should raise_error(RSIP::SIPParserError)
    end
  end

  it "parses uri with additional invalid byte sequences without raising" do
    uri = nil

    lambda { uri = RSIP::Message::Parser.parse_uri("sip:%a7foo%ff@example.com;user=phone;param=%fe") }.should_not raise_error
    uri.should be_an_instance_of SIPURI
  end

  it "rejects unknown methods in strict parser mode" do
    RSIP::Message::Parser.parse_request_line(build_request_line("FOOBAR"), :strict => true).should be_nil
  end

  it "rejects invalid URI param values in strict parser mode" do
    RSIP::Message::Parser.parse_uri("sip:user@example.com;transport=bogus", :strict => true).should be_nil
  end
end
