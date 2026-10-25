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
require "rsip/agent/configuration"

describe RSIP::Agent::Configuration do
  it "builds via nested DSL blocks" do
    config = described_class.build do |c|
      c.sip do |sip|
        sip.aor = "sip:alice@example.com"
        sip.outbound_proxy = "sip:proxy.example.com:5060"
        sip.realm = "example.com"
        sip.credentials = {
          "username" => "alice",
          "password" => "secret"
        }
      end

      c.transport do |t|
        t.protocols = %i[udp tcp wss]
        t.bind_host = "0.0.0.0"
        t.bind_port = 5060
        t.wss_url = "wss://sip.example.com/ws"
      end

      c.logging do |l|
        l.level = :info
        l.output = :stdout
        l.sip_trace = false
      end
    end

    config.sip.aor.should == "sip:alice@example.com"
    config.transport.protocols.should == %i[udp tcp wss]
    config.logging.level.should == :info
  end

  it "identity section does not expose allowed private hosts via inspect" do
    config = RSIP::Agent::Configuration.build do |c|
      c.sip do |s|
        s.aor = "sip:alice@example.com"
        s.outbound_proxy = "sip:proxy.example.com"
        s.credentials = { "username" => "alice", "password" => "secret" }
      end
      c.identity do |id|
        id.allowed_private_hosts = ["certs.internal.example.com"]
      end
    end

    inspect_output = config.identity.inspect

    expect(inspect_output).not_to include("certs.internal.example.com")
    expect(inspect_output).not_to include("allowed_private_hosts")
  end

  it "applies defaults for optional values" do
    config = described_class.build do |c|
      c.sip do |sip|
        sip.aor = "sip:alice@example.com"
        sip.outbound_proxy = "sip:proxy.example.com"
        sip.credentials = { "username" => "alice", "password" => "secret" }
      end
    end

    config.sip.register_expires.should == 3600
    config.transport.keep_alive.should == 25
    config.transport.dns_cache_ttl.should == 60
    config.logging.level.should == :info
  end

  it "collects validation errors instead of fail-fast" do
    expect do
      described_class.build do |c|
        c.sip do |sip|
          sip.aor = "not-a-sip-uri"
          sip.credentials = { "username" => "alice" }
        end

        c.transport do |t|
          t.protocols = %i[udp invalid]
          t.bind_port = 70000
        end
      end
    end.to raise_error(RSIP::SIPError, /aor|outbound_proxy|password|protocols|bind_port/)
  end

  it "validates wss_url when wss protocol is enabled" do
    expect do
      described_class.build do |c|
        c.sip do |sip|
          sip.aor = "sip:alice@example.com"
          sip.outbound_proxy = "sip:proxy.example.com"
          sip.credentials = { "username" => "alice", "password" => "secret" }
        end

        c.transport do |t|
          t.protocols = %i[wss]
          t.wss_url = "http://not-wss.example.com"
        end
      end
    end.to raise_error(RSIP::SIPError, /wss_url/)
  end

  it "raises clear error on unknown DSL keys" do
    expect do
      described_class.build do |c|
        c.sip do |sip|
          sip.aor = "sip:alice@example.com"
          sip.outbound_proxy = "sip:proxy.example.com"
          sip.credentials = { "username" => "alice", "password" => "secret" }
          sip.nope = true
        end
      end
    end.to raise_error(RSIP::SIPError, /Unknown config key: sip.nope/)
  end
end
