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
    send_action[:authorization_header].should == "Authorization"
  end

  ["algorithm=UNSUPPORTED-1", "qop=\"unsupported\"", "qop=\"\""].each do |offer|
    it "reports an authentication failure for #{offer} without sending a new request" do
      client.register
      challenge = "Digest realm=\"registrar.example.com\", nonce=\"abc123\", #{offer}"

      result = client.receive_response(response(401, "www-authenticate" => challenge))

      result.state.should == :unregistered
      result.actions.map { |action| action[:type] }.should == [:registration_challenge, :registration_failed]
      client.register.actions.first[:authorization].should be_nil
    end
  end

  it "retries unregister with authorization, zero expiry, and the original binding identity" do
    client = described_class.new(:username => "alice", :password => "secret",
                                 :contact_uri => "sip:alice@ua.example.com")
    initial = client.register.actions.first
    client.receive_response(response(200, "expires" => "100"))
    unregister = client.unregister.actions.first
    challenge = "Digest realm=\"registrar.example.com\", nonce=\"unregister\""

    result = client.receive_response(response(407, "proxy-authenticate" => challenge))
    retry_action = result.actions.last

    result.state.should == :unregistering
    retry_action.should include(:type => :send_unregister, :expires => 0,
                                :call_id => initial[:call_id], :contact_params => initial[:contact_params],
                                :contact_uri => "sip:alice@ua.example.com", :cseq => unregister[:cseq] + 1,
                                :authorization_header => "Proxy-Authorization")
    retry_action[:via_branch].should_not == unregister[:via_branch]
    retry_action[:authorization].should include("nonce=\"unregister\"")
    client.receive_response(response(200)).state.should == :unregistered
  end

  it "retries a challenged refresh with its requested lifetime and does not become registering" do
    client.register
    client.receive_response(response(200, "expires" => "100"))
    client.register(240)

    result = client.receive_response(response(401, "www-authenticate" => "Digest realm=\"x\", nonce=\"fresh\""))

    result.state.should == :refreshing
    result.actions.last.should include(:type => :send_register, :expires => 240)
  end

  it "can begin a new registration after a final refusal" do
    client.register
    client.receive_response(response(100)).actions.should be_empty
    refusal = client.receive_response(response(403))

    refusal.state.should == :unregistered
    refusal.actions.map { |action| action[:type] }.should == [:registration_failed]
    client.register.actions.first[:type].should == :send_register
  end

  it "preserves a still-valid binding after a refused refresh or unregister" do
    now = Time.at(1_700_000_000)
    client.register
    client.receive_response(response(200, "expires" => "120"), :now => now)
    client.register(240)

    refusal = client.receive_response(response(403), :now => now + 60)
    refusal.state.should == :registered
    refusal.actions.find { |a| a[:type] == :start_timer }[:timer][:interval_s].should == 30

    client.unregister
    client.receive_response(response(403), :now => now + 62).state.should == :registered
    client.timer_fired(:refresh_timer).actions.first[:expires].should == 120
    client.receive_response(response(403), :now => now + 120).state.should == :unregistered
  end

  it "preserves a live binding when a refresh challenge cannot be answered" do
    client.register
    client.receive_response(response(200, "expires" => "120"))
    client.register

    result = client.receive_response(response(401, "www-authenticate" => "Digest realm=\"x\", nonce=\"n\", qop=\"unknown\""))

    result.state.should == :registered
    result.actions.map { |action| action[:type] }.should include(:registration_failed, :start_timer)
  end

  it "uses proxy-authenticate header on 407 challenges" do
    client.register
    challenge = "Digest realm=\"registrar.example.com\", nonce=\"p407\""
    result = client.receive_response(response(407, "proxy-authenticate" => challenge))

    send_action = result.actions.detect { |a| a[:type] == :send_register }
    send_action[:authorization].should include("nonce=\"p407\"")
    send_action[:authorization_header].should == "Proxy-Authorization"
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

  it "uses a short grant without clamping and emits a warning" do
    client.register
    result = client.receive_response(response(200, "expires" => "30"))

    timer_action = result.actions.detect { |a| a[:type] == :start_timer }
    timer_action[:timer][:interval_s].should == 15
    result.actions.map { |a| a[:type] }.should include(:registration_warning)
    client.timer_fired(:refresh_timer).actions.first[:expires].should == 30
  end

  it "schedules refresh before even a one-second grant expires" do
    client.register
    result = client.receive_response(response(200, "expires" => "1"))

    result.actions.detect { |a| a[:type] == :start_timer }[:timer][:interval_s].should == 0.5
  end

  describe "registration_warning original_expires" do
    def short_expiry_warning(headers)
      client.register
      client.receive_response(response(200, headers)).actions.detect { |a| a[:type] == :registration_warning }
    end

    it "reports the Contact expires parameter when Expires disagrees" do
      warning = short_expiry_warning("contact" => "<sip:alice@ua.example.com>;expires=30", "expires" => "120")

      warning.should include(:message => "short_expiry", :original_expires => 30, :effective_expires => 30,
                             :minimum_expires => 60)
    end

    it "reports the Contact expires parameter when Expires is malformed" do
      warning = short_expiry_warning("contact" => "<sip:alice@ua.example.com>;expires=30", "expires" => "soon")

      warning[:original_expires].should == 30
    end

    it "reports the Expires header when the Contact parameter is malformed" do
      warning = short_expiry_warning("contact" => "<sip:alice@ua.example.com>;expires=abc", "expires" => "45")

      warning[:original_expires].should == 45
    end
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

    it "includes version 3" do
      hash["version"].should == 3
    end

    it "serializes state as a string" do
      hash["state"].should be_a(String)
    end

    it "exports an authenticated registration without credentials and restores without replay" do
      client.register
      challenge = "Digest realm=\"registrar.example.com\", nonce=\"before-snapshot\""
      retry_action = client.receive_response(response(401, "www-authenticate" => challenge)).actions.last
      retry_action[:authorization].should include("nonce=\"before-snapshot\"")
      client.receive_response(response(200, "expires" => "120"))

      snapshot = JSON.parse(JSON.dump(hash))
      snapshot["version"].should == 3
      snapshot["username"].should == "alice"
      snapshot.should_not have_key("password")
      snapshot.should_not have_key("authorization")
      snapshot.should_not have_key("authorization_header")

      restored = described_class.from_h(snapshot)
      refresh = restored.timer_fired(:refresh_timer).actions.first
      refresh[:call_id].should == retry_action[:call_id]
      refresh[:cseq].should == retry_action[:cseq] + 1
      refresh[:authorization].should be_nil
      refresh.should_not have_key(:authorization_header)
    end

    it "round-trips through from_h" do
      h = client.to_h
      restored = described_class.from_h(h, :password => "secret")
      restored.state.should == client.state
      restored.register
      restored.receive_response(response(200, "expires" => "120"))
      restored.registered?.should == true
    end

    it "restarts an interrupted initial registration without replaying credentials or queued refreshes" do
      initial = client.register(240).actions.first
      client.register
      client.receive_response(response(401, "www-authenticate" => "Digest realm=\"x\", nonce=\"old\""))
      restored = described_class.from_h(JSON.parse(JSON.dump(client.to_h)), :password => "secret")

      restored.state.should == :unregistered
      restored.receive_response(response(200)).actions.should be_empty
      restarted = restored.register(240).actions.first
      restarted.should include(:call_id => initial[:call_id], :cseq => initial[:cseq] + 2, :authorization => nil)

      challenge = "Digest realm=\"registrar.example.com\", nonce=\"abc123\", algorithm=MD5"
      result = restored.receive_response(response(401, "www-authenticate" => challenge))
      result.actions.last[:authorization].should include("nonce=\"abc123\"")
      restored.receive_response(response(200)).state.should == :registered
    end

    [:refresh, :unregister].each do |operation|
      it "recovers the prior binding after an interrupted #{operation} only until its original expiry" do
        now = Time.at(1_700_000_000)
        client = described_class.new(:contact_uri => "sip:alice@ua.example.com")
        client.register
        client.receive_response(response(200, "expires" => "120"), :now => now)
        if operation == :refresh
          client.timer_fired(:refresh_timer)
        else
          client.unregister
        end
        snapshot = JSON.parse(JSON.dump(client.to_h))

        restored = described_class.from_h(snapshot, :now => now + 100)
        restored.state.should == :registered
        restored.receive_response(response(200), :now => now + 100).actions.should be_empty
        restart = restored.unregister.actions.first
        restart.should include(:type => :send_unregister, :contact_uri => "sip:alice@ua.example.com",
                               :authorization => nil, :cseq => snapshot["cseq"])
        described_class.from_h(snapshot, :now => now + 120).state.should == :unregistered
      end
    end

    it "rejects a payload whose state is not one the machine enters" do
      expect { described_class.from_h(client.to_h.merge("state" => "bogus")) }
        .to raise_error(ArgumentError, /unknown registration state/)
    end

    it "rejects a payload with no state" do
      expect { described_class.from_h(client.to_h.reject { |key, _| key == "state" }) }
        .to raise_error(ArgumentError, /unknown registration state/)
    end

    it "rejects a payload with an unsupported version" do
      expect { described_class.from_h(hash.merge("version" => 4)) }
        .to raise_error(ArgumentError, /unsupported registration snapshot version/)
    end

    it "rejects a payload with no version" do
      expect { described_class.from_h(hash.reject { |key, _| key == "version" }) }
        .to raise_error(ArgumentError, /unsupported registration snapshot version/)
    end
  end

  describe ".from_h with a version 1 snapshot" do
    let(:legacy_snapshot) do
      {
        "version" => 1,
        "state" => "registered",
        "default_expires" => 3600,
        "max_auth_retries" => 3,
        "username" => "alice",
        "register_uri" => "sip:registrar.example.com",
        "sip_instance" => "urn:uuid:0a0fe739-6c87-4633-aefd-aa4a96c493bf",
        "reg_id" => 1,
        "auth_retries" => 0,
        "last_expires" => 120,
        "refresh_queued" => false,
        "cseq" => 3,
        "authorization" => "Digest username=\"alice\", nonce=\"legacy-nonce\"",
        "call_id" => "legacy@example.com",
        "last_clamped" => false,
        "outbound_supported" => false,
        "service_route" => []
      }
    end

    it "restores without replaying the stored authorization" do
      restored = described_class.from_h(legacy_snapshot)
      refresh = restored.timer_fired(:refresh_timer).actions.first

      refresh.should include(:call_id => "legacy@example.com", :cseq => 3, :expires => 120)
      refresh[:authorization].should be_nil
      refresh.should_not have_key(:authorization_header)
    end

    it "requires an explicit password to migrate a password-bearing snapshot" do
      expect { described_class.from_h(legacy_snapshot.merge("password" => "legacy-password")) }
        .to raise_error(ArgumentError, /explicit password/)
    end

    it "answers a fresh challenge with the explicit password after migration" do
      restored = described_class.from_h(legacy_snapshot.merge("password" => "legacy-password"), :password => "secret")
      restored.timer_fired(:refresh_timer)
      challenge = response(401, "www-authenticate" => "Digest realm=\"registrar.example.com\", nonce=\"fresh\"")
      retry_action = restored.receive_response(challenge).actions.last

      retry_action[:authorization].should include("nonce=\"fresh\"")
      retry_action[:authorization_header].should == "Authorization"
    end
  end
end
