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

describe RSIP::Registration::Client do
  let(:client) do
    described_class.new(
      :default_expires => 120,
      :max_auth_retries => 3,
      :username => "alice",
      :password => "secret",
      :register_uri => "sip:registrar.example.com"
    )
  end

  def response(status, headers = {})
    Struct.new(:status_code, :headers_by_key).new(
      status,
      lambda do |key|
        value = headers[key.to_s.downcase]
        next [] if value.nil?

        [Struct.new(:value).new(value)]
      end
    )
  end

  it "starts in unregistered state" do
    client.state.should == :unregistered
    client.registered?.should == false
  end

  it "transitions unregistered to registering on register" do
    result = client.register

    result.state.should == :registering
    result.actions.first[:type].should == :send_register
  end

  it "transitions registering to registered on 200 response" do
    client.register
    result = client.receive_response(response(200, "expires" => "120"))

    result.state.should == :registered
    result.actions.detect { |a| a[:type] == :start_timer }.should_not be_nil
  end

  it "starts refresh timer at expires/2" do
    client.register
    result = client.receive_response(response(200, "expires" => "100"))

    timer_action = result.actions.detect { |a| a[:type] == :start_timer }
    timer_action[:timer][:interval_s].should == 50
  end

  it "transitions registered to unregistering on unregister" do
    client.register
    client.receive_response(response(200, "expires" => "100"))

    result = client.unregister

    result.state.should == :unregistering
    result.actions.first[:type].should == :send_unregister
  end

  it "transitions unregistering to unregistered on 200 response" do
    client.register
    client.receive_response(response(200, "expires" => "100"))
    client.unregister

    result = client.receive_response(response(200))

    result.state.should == :unregistered
    client.registered?.should == false
  end

  it "handles 401 challenge by retrying register" do
    client.register
    result = client.receive_response(response(401, "www-authenticate" => "Digest realm=\"x\", nonce=\"n1\""))

    result.state.should == :registering
    result.actions.map { |a| a[:type] }.should include(:registration_challenge)
    result.actions.map { |a| a[:type] }.should include(:send_register)
  end

  it "computes digest authorization header for challenge" do
    client.register
    challenge = "Digest realm=\"registrar.example.com\", nonce=\"abc123\", algorithm=MD5, qop=\"auth\""
    result = client.receive_response(response(401, "www-authenticate" => challenge))

    send_action = result.actions.detect { |a| a[:type] == :send_register }
    send_action[:authorization].should_not be_nil
    send_action[:authorization].should include("Digest username=\"alice\"")
    send_action[:authorization].should include("realm=\"registrar.example.com\"")
    send_action[:authorization].should include("nonce=\"abc123\"")
  end

  it "uses proxy-authenticate header on 407 challenges" do
    client.register
    challenge = "Digest realm=\"registrar.example.com\", nonce=\"p407\""
    result = client.receive_response(response(407, "proxy-authenticate" => challenge))

    send_action = result.actions.detect { |a| a[:type] == :send_register }
    send_action[:authorization].should include("nonce=\"p407\"")
  end

  it "handles stale=true by retrying with updated nonce" do
    client.register
    first = "Digest realm=\"registrar.example.com\", nonce=\"oldnonce\""
    stale = "Digest realm=\"registrar.example.com\", nonce=\"newnonce\", stale=true"

    client.receive_response(response(401, "www-authenticate" => first))
    result = client.receive_response(response(401, "www-authenticate" => stale))

    send_action = result.actions.detect { |a| a[:type] == :send_register }
    send_action[:authorization].should include("nonce=\"newnonce\"")
  end

  it "fails after max auth retries" do
    client.register
    3.times { client.receive_response(response(401, "www-authenticate" => "Digest realm=\"x\", nonce=\"n\"")) }

    result = client.receive_response(response(401, "www-authenticate" => "Digest realm=\"x\", nonce=\"n\""))

    result.state.should == :unregistered
    result.actions.map { |a| a[:type] }.should include(:registration_failed)
  end

  it "transitions registered to refreshing on refresh timer and back to registered on 200" do
    client.register
    client.receive_response(response(200, "expires" => "60"))

    refresh = client.timer_fired(:refresh_timer)
    refresh.state.should == :refreshing

    done = client.receive_response(response(200, "expires" => "60"))
    done.state.should == :registered
  end

  it "preserves call_id across re-registration and increments cseq" do
    first = client.register.actions.first
    call_id = first[:call_id]
    cseq1 = first[:cseq]

    client.receive_response(response(200, "expires" => "120"))
    refresh = client.timer_fired(:refresh_timer)
    second = refresh.actions.first

    second[:call_id].should == call_id
    second[:cseq].should == cseq1 + 1
  end

  it "uses a new via branch for each re-registration" do
    first = client.register.actions.first
    branch1 = first[:via_branch]

    client.receive_response(response(200, "expires" => "120"))
    refresh = client.timer_fired(:refresh_timer)
    branch2 = refresh.actions.first[:via_branch]

    branch1.should_not == branch2
    branch1.should =~ /\Az9hG4bK/
    branch2.should =~ /\Az9hG4bK/
  end

  it "handles expiry 0 as immediate unregistered state" do
    client.register
    result = client.receive_response(response(200, "expires" => "0"))

    result.state.should == :unregistered
    result.actions.map { |a| a[:type] }.should include(:unregistered)
  end

  it "clamps short expiry and emits warning" do
    client.register
    result = client.receive_response(response(200, "expires" => "30"))

    timer_action = result.actions.detect { |a| a[:type] == :start_timer }
    timer_action[:timer][:interval_s].should == 30
    result.actions.map { |a| a[:type] }.should include(:registration_warning)
  end

  it "exposes unregistering? query" do
    client.register
    client.receive_response(response(200, "expires" => "60"))
    client.unregister

    client.unregistering?.should == true
  end

  describe "#service_route" do
    # RFC 3608 Section 6.1: the UA may store the Service-Route header field from
    # the 200 class response to REGISTER. The order MUST be preserved when there
    # is more than one header field or header field value.
    it "stores the Service-Route values in the order the response carried them" do
      client.register
      client.receive_response(response(200, "expires" => "120",
                                            "service-route" => "<sip:edge1.example.com;lr>, <sip:edge2.example.com;lr>"))

      client.service_route.should == ["sip:edge1.example.com;lr", "sip:edge2.example.com;lr"]
    end

    # RFC 3608 Section 6.1: if the latest 200 class response has no Service-Route
    # header field, the UA clears the stored service route.
    it "clears the service route when the latest 200 response carries none" do
      client.register
      client.receive_response(response(200, "expires" => "120",
                                            "service-route" => "<sip:edge.example.com;lr>"))
      client.register
      client.receive_response(response(200, "expires" => "120"))

      client.service_route.should == []
    end

    # RFC 3608 Section 6.1: if the re-registration request is refused, the UA
    # SHOULD discard any stored service route.
    it "discards the service route when a re-registration is refused" do
      client.register
      client.receive_response(response(200, "expires" => "120",
                                            "service-route" => "<sip:edge.example.com;lr>"))
      client.register
      client.receive_response(response(403))

      client.service_route.should == []
    end

    # RFC 3608 Section 6.1: a UA that chooses not to re-register SHOULD discard
    # any stored service route; removing the registration is that case.
    it "discards the service route when the registration is removed" do
      client.register
      client.receive_response(response(200, "expires" => "120",
                                            "service-route" => "<sip:edge.example.com;lr>"))
      client.unregister
      client.receive_response(response(200))

      client.service_route.should == []
    end

    it "round-trips the service route through to_h and from_h" do
      client.register
      client.receive_response(response(200, "expires" => "120",
                                            "service-route" => "<sip:edge.example.com;lr>"))
      restored = described_class.from_h(client.to_h)

      restored.service_route.should == ["sip:edge.example.com;lr"]
    end
  end

  describe "#to_h" do
    subject(:hash) { client.to_h }

    it "returns a Hash with String keys" do
      hash.keys.should all(be_a(String))
    end

    it "includes version 1" do
      hash["version"].should == 1
    end

    it "serializes state as a string" do
      hash["state"].should be_a(String)
    end

    it "includes username and password" do
      hash["username"].should == "alice"
      hash["password"].should == "secret"
    end

    it "round-trips through from_h" do
      h = client.to_h
      restored = described_class.from_h(h)
      restored.state.should == client.state
      restored.register
      restored.receive_response(response(200, "expires" => "120"))
      restored.registered?.should == true
    end
  end
end
