require "spec_helper"

include RSIP::Message

describe RSIP::Message::SIPURI do
  it "can be built" do
    SIPURI.new({}).should be_an_instance_of(SIPURI)
  end

  it "can be built" do
    SIPURI.new({}).should be_an_instance_of(SIPURI)
  end

  it "can convert host to fqdn" do
    SIPURI.new("host" => "127.0.0.1").host_as_fqdn.should =~ /localhost/
    SIPURI.new("host" => "localhost").host_as_fqdn.should =~ /localhost/
  end

  it "can convert host to ip" do
    ["::1", "127.0.0.1"].include?(SIPURI.new("host" => "127.0.0.1").host_as_ip).should be true
    ["::1", "127.0.0.1", "fe80::1%lo0"].include?(SIPURI.new("host" => "localhost").host_as_ip).should be true
  end

  it "can return user prefix" do
    SIPURI.new({ "user" => Parser.parse_user("222#2123334444") }).user.prefix.should
    SIPURI.new({ "user" => Parser.parse_user("2b2a2!2123334444") }).user.prefix(/^(\w+!).*$/).should == "2b2a2!"
  end

  it "can return user prefix" do
    SIPURI.new({ "user" => Parser.parse_user("222#2123334444") }).user.dialcode.should == "2123334444"
  end

  it "can return user npdi" do
    SIPURI.new({ "user" => Parser.parse_user("222#2123334444;npdi=yes") }).user.npdi.should
    SIPURI.new({ "user" => Parser.parse_user("222#2123334444;npdi=no") }).user.npdi.should == "no"
  end

  it "can return user npdi?" do
    SIPURI.new({ "user" => Parser.parse_user("222#2123334444;npdi=yes") }).user.npdi?.should be true
    SIPURI.new({ "user" => Parser.parse_user("222#2123334444;npdi=no") }).user.npdi?.should be false
    SIPURI.new({ "user" => Parser.parse_user("222#2123334444") }).user.npdi?.should be false
  end

  it "can return user rn" do
    SIPURI.new({ "user" => Parser.parse_user("222#2123334444;npdi=yes;rn=+12123332222") }).user.rn
    SIPURI.new({ "user" => Parser.parse_user("222#2123334444;npdi=yes;rn=+12123332222") }).user.rn(/([\s\-+a-zA-Z0-9]*)$/) == "2123332222"
  end

  it "can parse_full!" do
    sip_uri = SIPURI.new(full: "sip:999#50246380762@cp108.routengn.net;otg=3;npdi=yes;rn=2123334545")
    sip_uri.should be_an_instance_of(SIPURI)
    sip_uri.parse_full!
    sip_uri.should be_an_instance_of(SIPURI)
    sip_uri.host.should
    sip_uri.full.should == "sip:999#50246380762@cp108.routengn.net;otg=3;npdi=yes;rn=2123334545"
  end

  it "can uri_encode" do
    sip_uri = SIPURI.new(full: "sip:999#50246380762@cp108.routengn.net;otg=3;npdi=yes;rn=2123334545")
    s = sip_uri.uri_encode
    s.should == "sip:999%2350246380762@cp108.routengn.net;otg=3;npdi=yes;rn=2123334545"
  end

  it "keeps the received spelling until the URI is rebuilt" do
    escaped = "sip:999%2350246380762@cp108.routengn.net;otg=3"
    sip_uri = Parser.parse_uri(escaped)

    sip_uri.wire_uri.should == escaped
    sip_uri.regenerate.wire_uri.should == "sip:999#50246380762@cp108.routengn.net;otg=3"
    sip_uri.wire_uri.should == escaped
  end

  it "can regenerate" do
    sip_uri = Parser.parse_uri("sip:999#50246380762@cp108.routengn.net;otg=3;npdi;rn=2123334545")
    sip_uri.should be_an_instance_of(SIPURI)
    sip_uri.params["npdi"].should be_nil
    sip_uri.npdi?.should
    new_sip_uri = sip_uri.regenerate
    new_sip_uri.full.should

    sip_uri = Parser.parse_uri("sip:999#50246380762@cp108.routengn.net;otg=3;npdi=yes;rn=2123334545")
    sip_uri.should be_an_instance_of(SIPURI)
    sip_uri.user.full.should
    sip_uri.params["npdi"].should

    new_sip_uri = sip_uri.regenerate(user: { user: "777999#50246380763" }, params: { "ref" => "789" })
    new_sip_uri.should be_an_instance_of(SIPURI)
    new_sip_uri.full.should

    new_sip_uri = sip_uri.regenerate(user: { user: "777999#50246380763", params: { "xyz" => "doodoo" } },
                                     merge_params: { "ref" => "789" })
    new_sip_uri.should be_an_instance_of(SIPURI)
    new_sip_uri.full.should

    new_sip_uri = sip_uri.regenerate(merge_params: { "ref" => "789" }, blacklisted_params: %w[otg npdi])
    new_sip_uri.should be_an_instance_of(SIPURI)
    new_sip_uri.full.should

    sip_uri = Parser.parse_uri("sip:999#50246380762;npdi=yes;rn=2123334545@cp108.routengn.net;otg=3")
    new_sip_uri = sip_uri.regenerate(merge_params: { "ref" => "789" })
    new_sip_uri.should be_an_instance_of(SIPURI)
    new_sip_uri.full.should == "sip:999#50246380762;npdi=yes;rn=2123334545@cp108.routengn.net;otg=3;ref=789"
  end

  describe "historical URI encoding" do
    it "encodes user characters while preserving SIP delimiters" do
      user = SIPURI::SIPUser.new(user: "123#name%;rn=2123334545/a+b c")

      user.user_string.should == "123%23name%25;rn=2123334545/a+b%20c"
      user.user_string(false).should == "123#name%;rn=2123334545/a+b c"
    end

    it "round-trips a percent-encoded user without double-escaping" do
      encoded = "123%2350246380762"
      uri = Parser.parse_uri("sip:#{encoded}@example.com")

      uri.user.user_string.should == encoded
      rebuilt = uri.regenerate
      rebuilt.full.should == "sip:123#50246380762@example.com"
      Parser.parse_uri(rebuilt.full).user.user_string.should == encoded
      Parser.parse_uri(uri.uri_encode).user.user_string.should == encoded
    end

    it "escapes a literal percent exactly once after parsing" do
      uri = Parser.parse_uri("sip:123%25@example.com")

      uri.user.user_string.should == "123%25"
      uri.regenerate.user.user_string.should == "123%25"
    end

    it "encodes UTF-8 users as byte sequences" do
      user = SIPURI::SIPUser.new(user: "caf\u00E9\u96EA")

      user.user_string.should == "caf%C3%A9%E9%9B%AA"
      user.user_string(false).should == "caf\u00E9\u96EA"
      SIPURI.new(full: "sip:caf\u00E9\u96EA@example.com").uri_encode.should == "sip:caf%C3%A9%E9%9B%AA@example.com"
    end

    it "preserves UTF-8 users through parsing and rebuilding" do
      ["caf\u00E9\u96EA", "caf%C3%A9%E9%9B%AA"].each do |input|
        uri = Parser.parse_uri("sip:#{input}@example.com")

        uri.user.user.should == "caf\u00E9\u96EA"
        uri.user.user_string.should == "caf%C3%A9%E9%9B%AA"
        Parser.parse_uri(uri.regenerate.full).user.user_string.should == "caf%C3%A9%E9%9B%AA"
      end
    end

    it "encodes URI and user params with a positional raw-output opt-out" do
      params = { "tag" => "#% \u00E9", "rn" => "2123334545", "npdi" => nil, "lr" => "" }
      [SIPURI.new(params: params), SIPURI::SIPUser.new(params: params)].each do |object|
        object.params_string.should == "tag=%23%25%20%C3%A9;rn=2123334545;npdi;lr"
        object.params_string(false).should == "tag=#% \u00E9;rn=2123334545;npdi;lr"
      end
    end

    it "encodes headers while preserving separators and the raw-output opt-out" do
      uri = SIPURI.new(headers: { "Subject" => "#% \u00E9", "Priority" => "urgent" })

      uri.headers_string.should == "Subject=%23%25%20%C3%A9&Priority=urgent"
      uri.headers_string(false).should == "Subject=#% \u00E9&Priority=urgent"
    end

    it "builds URI and user params and headers with one encoding layer" do
      user = SIPURI::SIPUser.new(user: "123#name", params: { "tag" => "#%\u00E9" })
      uri = SIPURI.new(schema: "sip", user: user, host: "example.com",
                       params: { "tag" => "#%\u00E9" }, headers: { "Subject" => "#%\u00E9" })
      expected = "sip:123#name;tag=%23%25%C3%A9@example.com;tag=%23%25%C3%A9?Subject=%23%25%C3%A9"

      2.times do
        rebuilt = uri.regenerate
        rebuilt.user.build_full!
        2.times { rebuilt.build_full! }
        rebuilt.full.should == expected
        uri = rebuilt
      end
    end

    it "preserves encoded URI params across parse and rebuild cycles" do
      uri = Parser.parse_uri("sip:123%23name@example.com;tag=%23%25%C3%A9")

      2.times do
        rebuilt = uri.regenerate
        rebuilt.full.should == "sip:123#name@example.com;tag=%23%25%C3%A9"
        uri = Parser.parse_uri(rebuilt.full)
      end
    end

    it "preserves the routengn-ruby Contact template contract" do
      uri = RSIP::Message.parse(INVITE).request_uri.regenerate(
        user: { user: "123#50246380762" }, host: "127.0.0.1", port: "5060"
      )
      contact = "<sip:#{uri.user.user_string}@#{uri.host}:#{uri.port};#{uri.params_string}>"

      contact.should == "<sip:123%2350246380762@127.0.0.1:5060;otg=3;npdi=yes;rn=2123334545>"
      Parser.parse_uri(contact[1...-1]).rn.should == "2123334545"
    end

    it "preserves routengn-ruby user parameters before the host" do
      uri = Parser.parse_uri("sip:123%237772223333;npdi=yes;rn=2123334545;otg=4@1.1.1.1:5060").regenerate(port: "5060")
      contact = "<sip:#{uri.user.user_string};#{uri.user.params_string}@#{uri.host}:#{uri.port}>"

      contact.should == "<sip:123%237772223333;npdi=yes;rn=2123334545;otg=4@1.1.1.1:5060>"
      Parser.parse_uri(contact[1...-1]).user.rn.should == "2123334545"
    end
  end

  context "SIPUser" do
    it "can be built" do
      SIPURI::SIPUser.new({}).should be_an_instance_of(SIPURI::SIPUser)
    end

    it "can regenerate" do
      sip_user = Parser.parse_user("999#50246380762;abc=123;def=918")
      sip_user.should be_an_instance_of(SIPURI::SIPUser)
      sip_user.user.should
      sip_user.params["abc"].should

      new_sip_user = sip_user.regenerate(user: "777999#50246380763", params: { "ref" => "789" })
      new_sip_user.should be_an_instance_of(SIPURI::SIPUser)
      new_sip_user.full.should

      new_sip_user = sip_user.regenerate(user: "777999#50246380763", merge_params: { "ref" => "789" })
      new_sip_user.should be_an_instance_of(SIPURI::SIPUser)
      new_sip_user.full.should

      new_sip_user = sip_user.regenerate(user: "777999#50246380763", merge_params: { "ref" => "789" },
                                         blacklisted_params: ["abc"])
      new_sip_user.should be_an_instance_of(SIPURI::SIPUser)
      new_sip_user.full.should == "777999#50246380763;def=918;ref=789"
    end
  end
end
