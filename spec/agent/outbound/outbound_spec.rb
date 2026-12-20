# The agent tier itself raises LoadError below Ruby 3.3 (see lib/rsip/agent.rb),
# so these specs only run where the tier is available.
if RUBY_VERSION < "3.3"
  RSpec.describe "RSIP agent tier" do
    it "requires Ruby >= 3.3" do
      skip "RSIP agent tier requires Ruby >= 3.3"
    end
  end
  return
end

require "spec_helper"
require "rsip/registration/client"

describe "Outbound negotiation" do
  let(:client) do
    RSIP::Registration::Client.new(
      :default_expires => 120,
      :username => "alice",
      :password => "secret",
      :register_uri => "sip:registrar.example.com",
      :sip_instance => "urn:uuid:11111111-2222-3333-4444-555555555555",
      :reg_id => 7
    )
  end

  def response(status, headers = {})
    Struct.new(:status_code) do
      define_method(:headers_by_key) do |key|
        value = headers[key.to_s.downcase]
        next [] if value.nil?

        [Struct.new(:value).new(value)]
      end
    end.new(status)
  end

  it "includes +sip.instance and reg-id but no ob in register contact params" do
    action = client.register.actions.first
    params = action[:contact_params]

    params["+sip.instance"].should == "\"<urn:uuid:11111111-2222-3333-4444-555555555555>\""
    params["reg-id"].should == "7"
    # RFC 5626 Section 4.1: ob belongs on dialog-forming Contacts, not REGISTER.
    params.should_not have_key("ob")
  end

  it "detects outbound support from Supported header" do
    client.register
    result = client.receive_response(response(200, "supported" => "path, outbound, gruu", "expires" => "120"))

    result.actions.map { |a| a[:type] }.should include(:outbound_negotiated)
    client.outbound_supported?.should == true
  end

  it "detects outbound requirement from Require header" do
    client.register
    client.receive_response(response(200, "require" => "outbound", "expires" => "120"))

    client.outbound_supported?.should == true
  end

  it "falls back to non-outbound when headers do not advertise outbound" do
    client.register
    result = client.receive_response(response(200, "supported" => "path, gruu", "expires" => "120"))

    result.actions.map { |a| a[:type] }.should include(:outbound_fallback)
    client.outbound_supported?.should == false
  end
end
