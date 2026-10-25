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
require "tmpdir"
require "yaml"
require "rsip/agent/configuration"

describe RSIP::Agent do
  def with_temp_yaml(data)
    Dir.mktmpdir do |dir|
      path = File.join(dir, "agent.yml")
      File.write(path, data.to_yaml)
      yield(path)
    end
  end

  it "loads yaml config and maps to configuration sections" do
    data = {
      "sip" => {
        "aor" => "sip:alice@example.com",
        "outbound_proxy" => "sip:proxy.example.com",
        "credentials" => {
          "username" => "alice",
          "password" => "secret"
        },
        "register_expires" => 1800
      },
      "transport" => {
        "protocols" => ["udp", "tcp"],
        "bind_host" => "127.0.0.1",
        "bind_port" => 5061,
        "keep_alive" => 30,
        "dns_cache_ttl" => 90
      },
      "logging" => {
        "level" => "info",
        "output" => "stdout",
        "sip_trace" => true
      }
    }

    with_temp_yaml(data) do |path|
      config = described_class.from_config(path)

      config.sip.aor.should == "sip:alice@example.com"
      config.sip.register_expires.should == 1800
      config.transport.bind_port.should == 5061
      config.transport.keep_alive.should == 30
      config.logging.sip_trace.should == true
    end
  end

  it "supports programmatic override after yaml load" do
    data = {
      "sip" => {
        "aor" => "sip:alice@example.com",
        "outbound_proxy" => "sip:proxy.example.com",
        "credentials" => {
          "username" => "alice",
          "password" => "secret"
        }
      },
      "transport" => {
        "protocols" => ["udp", "tcp"],
        "keep_alive" => 25
      }
    }

    with_temp_yaml(data) do |path|
      config = described_class.from_config(path) do |c|
        c.transport do |t|
          t.keep_alive = 40
        end
      end

      config.transport.keep_alive.should == 40
    end
  end

  it "raises clear error for missing config file" do
    expect do
      described_class.from_config("/tmp/definitely-missing-rsip-agent-config.yml")
    end.to raise_error(RSIP::SIPError, /Config file not found/)
  end

  it "raises clear error when yaml root is not a hash" do
    Dir.mktmpdir do |dir|
      path = File.join(dir, "agent.yml")
      File.write(path, ["not", "a", "hash"].to_yaml)

      expect do
        described_class.from_config(path)
      end.to raise_error(RSIP::SIPError, /root must be a mapping/)
    end
  end
end
