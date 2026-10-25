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
require "rsip/outbound/flow"
require "rsip/outbound/keep_alive"

describe "Outbound integration" do
  ProxyResponse = Struct.new(:status_code, :headers) do
    def headers_by_key(key)
      value = headers[key.to_s.downcase]
      return [] if value.nil?

      [Struct.new(:value).new(value)]
    end
  end

  class OutboundCapableProxy
    attr_reader :requests

    def initialize
      @requests = []
    end

    def register(action)
      @requests << action
      ProxyResponse.new(200, {
        "supported" => "outbound, path",
        "expires" => "120"
      })
    end
  end

  class OutboundSession
    attr_reader :flow, :client, :keep_alive

    def initialize(client)
      @client = client
      @keep_alive = RSIP::Outbound::KeepAlive.new(:transport => :tcp, :interval_s => 25, :idle_threshold_s => 60)
      @flow = nil
    end

    def register(proxy, host, port)
      send_action = @client.register.actions.first
      response = proxy.register(send_action)
      @client.receive_response(response)
      establish_flow(host, port)
    end

    def on_connection_drop(reason)
      return unless @flow

      @flow.mark_failed!(reason)
    end

    def re_register(proxy, host, port)
      send_action = @client.register.actions.first
      response = proxy.register(send_action)
      @client.receive_response(response)
      establish_flow(host, port)
    end

    def keep_alive_tick(now, should_fail: false)
      actions = @keep_alive.tick(now)
      if should_fail && actions.any? && @flow
        @flow.mark_failed!("keep_alive_timeout")
      end
      actions
    end

    private

    def establish_flow(host, port)
      @flow = RSIP::Outbound::Flow.new(
        :transport => :tcp,
        :remote_host => host,
        :remote_port => port
      )
    end
  end

  let(:client) do
    RSIP::Registration::Client.new(
      :default_expires => 120,
      :max_auth_retries => 3,
      :username => "alice",
      :password => "secret",
      :register_uri => "sip:registrar.example.com",
      :sip_instance => "urn:uuid:aaaaaaaa-bbbb-cccc-dddd-eeeeeeeeeeee",
      :reg_id => 1
    )
  end

  it "registers outbound and establishes active flow" do
    proxy = OutboundCapableProxy.new
    session = OutboundSession.new(client)

    result = session.register(proxy, "198.51.100.20", 5060)

    session.flow.should_not be_nil
    session.flow.active?.should == true
    session.client.outbound_supported?.should == true
  end

  it "detects flow failure through keep-alive timeout simulation" do
    proxy = OutboundCapableProxy.new
    session = OutboundSession.new(client)
    session.register(proxy, "198.51.100.20", 5060)

    session.keep_alive_tick(Time.at(0))
    actions = session.keep_alive_tick(Time.at(25), :should_fail => true)

    actions.map { |a| a[:type] }.should include(:send_keep_alive)
    session.flow.failed?.should == true
    session.flow.failure_reason.should == "keep_alive_timeout"
  end

  it "re-registers on a new flow after connection drop" do
    proxy = OutboundCapableProxy.new
    session = OutboundSession.new(client)
    session.register(proxy, "198.51.100.20", 5060)

    old_token = session.flow.token
    session.on_connection_drop("tcp_reset")
    session.flow.failed?.should == true

    session.re_register(proxy, "198.51.100.21", 5060)

    session.flow.active?.should == true
    session.flow.token.should_not == old_token
    session.flow.remote_host.should == "198.51.100.21"
  end
end
