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

describe "Registration integration" do
  let(:client) do
    RSIP::Registration::Client.new(
      :default_expires => 120,
      :max_auth_retries => 3,
      :username => "alice",
      :password => "secret",
      :register_uri => "sip:registrar.example.com"
    )
  end

  it "registers and reaches registered state" do
    proxy = SpecSupport::MockProxy.new(:mode => :ok, :expires => 120)

    start = client.register
    response = proxy.handle(start.actions.first)
    done = client.receive_response(response)

    done.state.should == :registered
    done.actions.map { |a| a[:type] }.should include(:start_timer)
  end

  it "refreshes registration when timer fires" do
    proxy = SpecSupport::MockProxy.new(:mode => :ok, :expires => 120)

    first = client.register
    client.receive_response(proxy.handle(first.actions.first))

    refresh = client.timer_fired(:refresh_timer)
    refresh.state.should == :refreshing

    done = client.receive_response(proxy.handle(refresh.actions.first))
    done.state.should == :registered
  end

  it "handles one auth challenge then succeeds" do
    proxy = SpecSupport::MockProxy.new(:mode => :auth_once, :expires => 120)

    start = client.register
    challenged = client.receive_response(proxy.handle(start.actions.first))

    challenged.actions.map { |a| a[:type] }.should include(:registration_challenge)
    retry_action = challenged.actions.detect { |a| a[:type] == :send_register }
    retry_action[:authorization].should_not be_nil

    done = client.receive_response(proxy.handle(retry_action))
    done.state.should == :registered
  end

  # The application owns the AOR, Contact, transport, and request construction.
  def render_register(action)
    headers = [
      "Via: SIP/2.0/UDP ua.example.com;branch=#{action.fetch(:via_branch)}",
      "From: <sip:alice@example.com>;tag=alice",
      "To: <sip:alice@example.com>",
      "Call-ID: #{action.fetch(:call_id)}",
      "CSeq: #{action.fetch(:cseq)} REGISTER",
      "Max-Forwards: 70",
      "Contact: <sip:alice@ua.example.com>",
      "Expires: #{action.fetch(:expires)}",
      "Content-Length: 0"
    ]
    if action[:authorization]
      headers << "#{action.fetch(:authorization_header)}: #{action[:authorization]}"
    end

    SIPRequest.build("REGISTER", "sip:registrar.example.com", "2.0", headers.map { |line| Header.parse_line(line) }).serialize
  end

  shared_examples "a wire authentication header" do |status, challenge_name, header_name, other_name|
    it "renders only #{header_name} after a #{status} and on a subsequent refresh" do
      initial = render_register(client.register.actions.first)
      initial.should_not match(/^(?:Proxy-)?Authorization:/)

      challenge = Header.parse_line("#{challenge_name}: Digest realm=\"registrar.example.com\", nonce=\"wire\"")
      retry_action = client.receive_response(SIPResponse.build("2.0", status, [challenge])).actions.last
      retry_wire = render_register(retry_action)
      retry_wire.should match(/^#{header_name}: Digest .*nonce="wire"/)
      retry_wire.should_not match(/^#{other_name}:/)

      client.receive_response(SIPResponse.build("2.0", 200, [Header.parse_line("Expires: 120")]))
      refresh_wire = render_register(client.timer_fired(:refresh_timer).actions.first)
      refresh_wire.should match(/^#{header_name}: Digest .*nonce="wire"/)
      refresh_wire.should_not match(/^#{other_name}:/)
    end
  end

  include_examples "a wire authentication header", 401, "WWW-Authenticate", "Authorization", "Proxy-Authorization"
  include_examples "a wire authentication header", 407, "Proxy-Authenticate", "Proxy-Authorization", "Authorization"

  it "unregisters with expires zero" do
    proxy = SpecSupport::MockProxy.new(:mode => :ok, :expires => 120)

    start = client.register
    client.receive_response(proxy.handle(start.actions.first))

    unreg = client.unregister
    unreg.state.should == :unregistering
    unreg.actions.first[:expires].should == 0

    done = client.receive_response(proxy.handle_unregister(unreg.actions.first))
    done.state.should == :unregistered
  end
end
