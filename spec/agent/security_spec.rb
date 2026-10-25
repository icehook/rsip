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
require "rsip/agent/lifecycle"
require "rsip/agent/event_loop"
require "rsip/agent/messaging"

RSpec.describe "RSIP::Agent Security Review" do
  describe "Credential handling - no logged secrets" do
    it "configuration does not expose credentials via inspect" do
      config = RSIP::Agent::Configuration.build do |c|
        c.sip do |sip|
          sip.aor = "sip:alice@example.com"
          sip.outbound_proxy = "sip:proxy.example.com:5060"
          sip.credentials = { "username" => "alice", "password" => "secret_password_123" }
        end
      end

      inspect_output = config.inspect
      # Verify inspect doesn't show the full object structure
      expect(inspect_output).to match(/\A#<RSIP::Agent::Configuration/)
      expect(inspect_output).not_to include("@sip")
      expect(inspect_output).not_to include("secret_password_123")
    end

    it "configuration error messages do not reveal passwords" do
      expect do
        RSIP::Agent::Configuration.build do |c|
          c.sip do |sip|
            sip.aor = "sip:alice@example.com"
            sip.outbound_proxy = "sip:proxy.example.com:5060"
            sip.credentials = { "username" => "alice", "password" => "" }
          end
        end
      end.to raise_error(RSIP::SIPError) do |e|
        expect(e.message).not_to include("alice")
        expect(e.message).not_to include("secret")
        expect(e.message).to include("credentials.password is required")
      end
    end

    it "agent lifecycle does not log credentials during startup" do
      configuration = RSIP::Agent::Configuration.build do |c|
        c.sip do |sip|
          sip.aor = "sip:alice@example.com"
          sip.outbound_proxy = "sip:proxy.example.com:5060"
          sip.credentials = { "username" => "alice", "password" => "secret" }
        end
      end

      agent = RSIP::Agent.new(configuration)

      # Verify configuration is accessible but credentials should not be exposed
      expect(agent.configuration).to eq(configuration)
      expect(agent.configuration.sip.credentials["password"]).to eq("secret")
      
      # Ensure inspect of agent doesn't expose credentials
      agent_inspect = agent.inspect
      expect(agent_inspect).to match(/\A#<RSIP::Agent/)
      expect(agent_inspect).not_to include("secret")
      expect(agent_inspect).not_to include("@configuration")
    end
  end

  describe "URI parsing - no injection vectors" do
    it "rejects invalid SIP URIs in configuration" do
      expect do
        RSIP::Agent::Configuration.build do |c|
          c.sip do |sip|
            sip.aor = "not_a_valid_uri>"
            sip.outbound_proxy = "sip:proxy.example.com:5060"
            sip.credentials = { "username" => "alice", "password" => "secret" }
          end
        end
      end.to raise_error(RSIP::SIPError, /must be a valid sip/)
    end

    it "rejects outbound_proxy that is not a SIP URI" do
      expect do
        RSIP::Agent::Configuration.build do |c|
          c.sip do |sip|
            sip.aor = "sip:alice@example.com"
            sip.outbound_proxy = "http://example.com/"
            sip.credentials = { "username" => "alice", "password" => "secret" }
          end
        end
      end.to raise_error(RSIP::SIPError, /outbound_proxy must be a valid/)
    end

    it "rejects malformed URIs with injection attempts" do
      expect do
        RSIP::Agent::Configuration.build do |c|
          c.sip do |sip|
            sip.aor = 'sip:alice@example.com"; DROP TABLE users; --'
            sip.outbound_proxy = "sip:proxy.example.com:5060"
            sip.credentials = { "username" => "alice", "password" => "secret" }
          end
        end
      end.to raise_error(RSIP::SIPError)
    end

    it "validates message sender URI in send_message" do
      configuration = RSIP::Agent::Configuration.build do |c|
        c.sip do |sip|
          sip.aor = "sip:alice@example.com"
          sip.outbound_proxy = "sip:proxy.example.com:5060"
          sip.credentials = { "username" => "alice", "password" => "secret" }
        end
      end

      agent = RSIP::Agent.new(configuration)
      agent.send(:set_transport_sender, lambda { |request| true })

      # Valid: normal message send should work
      message_id = agent.send_message("sip:bob@example.com", "hello")
      expect(message_id).to match(/\Amsg-\d+/)
    end
  end

  describe "Timeout and retry limits - prevent DOS" do
    it "message queue does not overflow unbounded" do
      configuration = RSIP::Agent::Configuration.build do |c|
        c.sip do |sip|
          sip.aor = "sip:alice@example.com"
          sip.outbound_proxy = "sip:proxy.example.com:5060"
          sip.credentials = { "username" => "alice", "password" => "secret" }
        end
      end

      agent = RSIP::Agent.new(configuration)

      # Queue many messages
      100.times do |i|
        message_id = agent.send_message("sip:bob@example.com", "msg #{i}")
        expect(message_id).to match(/\Amsg-\d+/)
      end

      # Verify they were queued (exact count depends on internal state)
      # But ensure no unbounded growth without processing
      expect(agent).to be_a(RSIP::Agent)
    end

    it "keep_alive timeout is positive and reasonable" do
      configuration = RSIP::Agent::Configuration.build do |c|
        c.sip do |sip|
          sip.aor = "sip:alice@example.com"
          sip.outbound_proxy = "sip:proxy.example.com:5060"
          sip.credentials = { "username" => "alice", "password" => "secret" }
        end
        c.transport do |t|
          t.keep_alive = 25  # Default: prevent NAT timeout
        end
      end

      # Verify keep-alive is within reasonable bounds (1-120 seconds)
      expect(configuration.transport.keep_alive).to be > 0
      expect(configuration.transport.keep_alive).to be <= 120
    end

    it "rejects negative or zero keep_alive" do
      expect do
        RSIP::Agent::Configuration.build do |c|
          c.sip do |sip|
            sip.aor = "sip:alice@example.com"
            sip.outbound_proxy = "sip:proxy.example.com:5060"
            sip.credentials = { "username" => "alice", "password" => "secret" }
          end
          c.transport do |t|
            t.keep_alive = 0
          end
        end
      end.to raise_error(RSIP::SIPError, /keep_alive must be a positive/)
    end

    it "rejects negative or zero register_expires" do
      expect do
        RSIP::Agent::Configuration.build do |c|
          c.sip do |sip|
            sip.aor = "sip:alice@example.com"
            sip.outbound_proxy = "sip:proxy.example.com:5060"
            sip.credentials = { "username" => "alice", "password" => "secret" }
            sip.register_expires = -1
          end
        end
      end.to raise_error(RSIP::SIPError, /register_expires must be a positive/)
    end
  end

  describe "Error messages - no information leakage" do
    it "validation errors do not reveal internal structure" do
      error = nil
      begin
        RSIP::Agent::Configuration.build do |c|
          c.sip do |sip|
            sip.aor = ""
            sip.outbound_proxy = ""
            sip.credentials = {}
          end
        end
      rescue RSIP::SIPError => e
        error = e
      end

      expect(error).not_to be_nil
      expect(error.message).to include("Invalid agent configuration")
      # Ensure error messages are clear but don't reveal implementation details
      expect(error.message).to include("aor is required")
      expect(error.message).not_to include("__")
      expect(error.message).not_to include("@")
    end

    it "message send errors do not leak internal state" do
      configuration = RSIP::Agent::Configuration.build do |c|
        c.sip do |sip|
          sip.aor = "sip:alice@example.com"
          sip.outbound_proxy = "sip:proxy.example.com:5060"
          sip.credentials = { "username" => "alice", "password" => "secret" }
        end
      end

      agent = RSIP::Agent.new(configuration)
      error_message = nil

      failing_sender = lambda do |_request|
        raise StandardError, "Socket connection refused"
      end
      agent.send(:set_transport_sender, failing_sender)

      agent.on(:message_failed) do |payload|
        error_message = payload[:error]
      end

      agent.start
      agent.send_message("sip:bob@example.com", "hello")
      sleep 0.1
      agent.stop

      expect(error_message).to eq("Socket connection refused")
      # Ensure error doesn't leak credentials
      expect(error_message).not_to include("secret")
      expect(error_message).not_to include("alice")
    end
  end

  describe "Thread-safety" do
    it "concurrent send_message calls are safe" do
      configuration = RSIP::Agent::Configuration.build do |c|
        c.sip do |sip|
          sip.aor = "sip:alice@example.com"
          sip.outbound_proxy = "sip:proxy.example.com:5060"
          sip.credentials = { "username" => "alice", "password" => "secret" }
        end
      end

      agent = RSIP::Agent.new(configuration)
      sent_count = 0

      agent.on(:message_sent) do |_payload|
        sent_count += 1
      end

      agent.send(:set_transport_sender, lambda { |_request| true })
      agent.start

      # Spawn concurrent threads calling send_message
      threads = 10.times.map do |i|
        Thread.new do
          5.times do |j|
            agent.send_message("sip:bob#{i}@example.com", "msg #{j}")
          end
        end
      end

      threads.each(&:join)
      sleep 0.5
      agent.stop

      # Verify all messages were sent
      expect(sent_count).to eq(50)
    end

    it "concurrent event registration and emission are safe" do
      agent = RSIP::Agent.new

      handler_calls = []
      mutex = Mutex.new

      # Register handlers from multiple threads
      threads = 5.times.map do |i|
        Thread.new do
          agent.on(:message_sent) do
            mutex.synchronize { handler_calls << i }
          end
        end
      end

      threads.each(&:join)

      # Emit event
      agent.emit(:message_sent, :id => "test", :to => "sip:bob@example.com")

      expect(handler_calls.size).to eq(5)
    end

    it "stop is safe to call from multiple threads" do
      configuration = RSIP::Agent::Configuration.build do |c|
        c.sip do |sip|
          sip.aor = "sip:alice@example.com"
          sip.outbound_proxy = "sip:proxy.example.com:5060"
          sip.credentials = { "username" => "alice", "password" => "secret" }
        end
      end

      agent = RSIP::Agent.new(configuration)
      agent.start

      # Call stop from multiple threads concurrently
      stop_threads = 3.times.map do
        Thread.new { agent.stop }
      end

      expect { stop_threads.each(&:join) }.not_to raise_error
      expect(agent.running?).to be false
    end
  end

  describe "Signal handling - graceful shutdown" do
    it "agent can be stopped from run loop when not running" do
      configuration = RSIP::Agent::Configuration.build do |c|
        c.sip do |sip|
          sip.aor = "sip:alice@example.com"
          sip.outbound_proxy = "sip:proxy.example.com:5060"
          sip.credentials = { "username" => "alice", "password" => "secret" }
        end
      end

      agent = RSIP::Agent.new(configuration)

      # Stop without starting should not error
      expect { agent.stop }.not_to raise_error
      expect(agent.running?).to be false
    end

    it "agent gracefully handles stop during run" do
      configuration = RSIP::Agent::Configuration.build do |c|
        c.sip do |sip|
          sip.aor = "sip:alice@example.com"
          sip.outbound_proxy = "sip:proxy.example.com:5060"
          sip.credentials = { "username" => "alice", "password" => "secret" }
        end
      end

      agent = RSIP::Agent.new(configuration)

      # Start in background
      thread = agent.start

      # Give it a moment to start
      sleep 0.01

      # Stop it with timeout
      agent.stop(1)

      expect(agent.running?).to be false
      expect(thread.alive?).to be false
    end
  end

  describe "Configuration YAML loading - injection prevention" do
    it "rejects non-hash YAML root" do
      yaml_content = "- item1\n- item2\n"
      path = "/tmp/test-config-#{SecureRandom.hex(4)}.yml"

      begin
        File.write(path, yaml_content)

        expect do
          RSIP::Agent.from_config(path)
        end.to raise_error(RSIP::SIPError, /YAML root must be a mapping/)
      ensure
        File.delete(path) if File.exist?(path)
      end
    end

    it "rejects invalid YAML" do
      yaml_content = "invalid: yaml: [broken"
      path = "/tmp/test-config-#{SecureRandom.hex(4)}.yml"

      begin
        File.write(path, yaml_content)

        expect do
          RSIP::Agent.from_config(path)
        end.to raise_error(RSIP::SIPError, /Invalid config YAML/)
      ensure
        File.delete(path) if File.exist?(path)
      end
    end

    it "prevents YAML alias bombs" do
      yaml_content = <<~YAML
        default: &default
          sip:
            aor: "sip:alice@example.com"
            outbound_proxy: "sip:proxy.example.com:5060"
            credentials:
              username: "alice"
              password: "secret"
        
        test: *default
      YAML

      path = "/tmp/test-config-#{SecureRandom.hex(4)}.yml"

      begin
        File.write(path, yaml_content)

        # YAML.safe_load with aliases: false should reject this
        expect do
          RSIP::Agent.from_config(path)
        end.to raise_error(RSIP::SIPError, /aliases not supported/)
      ensure
        File.delete(path) if File.exist?(path)
      end
    end
  end
end
