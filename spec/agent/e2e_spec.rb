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
require "securerandom"

RSpec.describe "RSIP Agent End-to-End Workflows" do
  describe "Full agent lifecycle: configure, start, send message, stop" do
    it "runs a complete agent workflow: configuration → startup → message send → shutdown" do
      config = RSIP::Agent::Configuration.build do |c|
        c.sip do |sip|
          sip.aor = "sip:alice@example.com"
          sip.outbound_proxy = "sip:proxy.example.com:5060"
          sip.credentials = { "username" => "alice", "password" => "secret" }
          sip.register_expires = 3600
          sip.outbound = true
        end

        c.transport do |t|
          t.protocols = %i[udp tcp]
          t.bind_host = "127.0.0.1"
          t.bind_port = 5060
          t.keep_alive = 25
          t.dns_cache_ttl = 60
        end

        c.logging do |l|
          l.level = :info
          l.output = :stdout
          l.sip_trace = false
        end
      end

      # Verify config is valid
      expect(config).to be_a(RSIP::Agent::Configuration)
      expect(config.sip.aor).to eq("sip:alice@example.com")
      expect(config.sip.credentials["username"]).to eq("alice")

      # Create and configure agent
      agent = RSIP::Agent.new(config)
      expect(agent.configuration).to eq(config)

      # Set up event callbacks
      events = []
      agent.on(:message_sent) { |p| events << [:sent, p] }
      agent.on(:message_failed) { |p| events << [:failed, p] }

      # Mock transport sender for testing
      agent.send(:set_transport_sender, lambda { |_request| true })

      # Start agent in background
      thread = agent.start
      expect(agent.running?).to be true
      expect(thread.alive?).to be true

      # Send a message
      msg_id = agent.send_message("sip:bob@example.com", "Hello Bob!")
      expect(msg_id).to match(/\Amsg-\d+/)

      # Wait for event processing
      sleep 0.2

      # Verify message was sent
      expect(events.length).to be > 0
      sent_events = events.select { |e| e[0] == :sent }
      expect(sent_events.length).to eq(1)
      expect(sent_events[0][1][:id]).to eq(msg_id)
      expect(sent_events[0][1][:to]).to eq("sip:bob@example.com")

      # Stop agent
      agent.stop
      sleep 0.1
      expect(agent.running?).to be false
      expect(thread.alive?).to be false
    end

    it "supports concurrent message sends during agent lifetime" do
      config = RSIP::Agent::Configuration.build do |c|
        c.sip do |sip|
          sip.aor = "sip:alice@example.com"
          sip.outbound_proxy = "sip:proxy.example.com:5060"
          sip.credentials = { "username" => "alice", "password" => "secret" }
        end
      end

      agent = RSIP::Agent.new(config)
      sent_count = Mutex.new
      sent_messages = []

      agent.on(:message_sent) do |payload|
        sent_count.synchronize { sent_messages << payload[:id] }
      end

      agent.send(:set_transport_sender, lambda { |_request| true })
      agent.start

      # Send 10 messages from 5 concurrent threads
      threads = 5.times.map do |i|
        Thread.new do
          2.times do |j|
            agent.send_message("sip:user#{i}-#{j}@example.com", "msg #{i}-#{j}")
            sleep 0.01  # Small delay between sends
          end
        end
      end

      threads.each(&:join)
      sleep 0.3  # Wait for event processing

      agent.stop

      # Verify all messages were sent
      expect(sent_messages.length).to eq(10)
    end
  end

  describe "YAML configuration loading" do
    it "loads configuration from YAML file and applies overrides" do
      yaml_content = <<~YAML
        sip:
          aor: "sip:alice@example.com"
          outbound_proxy: "sip:proxy.example.com:5060"
          credentials:
            username: "alice"
            password: "secret"
          register_expires: 1800
          outbound: true

        transport:
          protocols:
            - udp
            - tcp
          bind_host: "127.0.0.1"
          bind_port: 5060
          keep_alive: 25
          dns_cache_ttl: 60

        logging:
          level: info
          output: stdout
          sip_trace: false
      YAML

      path = "/tmp/test-e2e-config-#{SecureRandom.hex(4)}.yml"

      begin
        File.write(path, yaml_content)

        # Load from YAML with override
        config = RSIP::Agent.from_config(path) do |c|
          c.sip do |sip|
            sip.register_expires = 7200  # Override
          end
        end

        expect(config.sip.aor).to eq("sip:alice@example.com")
        expect(config.sip.register_expires).to eq(7200)  # Override applied
        expect(config.sip.outbound).to be true
        # YAML loads protocols as strings; configuration converts them to symbols
        expect(config.transport.protocols.map(&:to_sym)).to eq(%i[udp tcp])
      ensure
        File.delete(path) if File.exist?(path)
      end
    end
  end

  describe "Agent event emission patterns" do
    it "emits ordered events for message lifecycle" do
      config = RSIP::Agent::Configuration.build do |c|
        c.sip do |sip|
          sip.aor = "sip:alice@example.com"
          sip.outbound_proxy = "sip:proxy.example.com:5060"
          sip.credentials = { "username" => "alice", "password" => "secret" }
        end
      end

      agent = RSIP::Agent.new(config)
      event_sequence = []

      agent.on(:message) { |_p| event_sequence << :message }
      agent.on(:message_sent) { |_p| event_sequence << :message_sent }

      agent.send(:set_transport_sender, lambda { |_request| true })
      agent.start

      agent.send_message("sip:bob@example.com", "test")
      sleep 0.2

      agent.stop

      # Verify event order: message → message_sent
      expect(event_sequence).to eq([:message, :message_sent])
    end

    it "isolates exceptions in event handlers" do
      config = RSIP::Agent::Configuration.build do |c|
        c.sip do |sip|
          sip.aor = "sip:alice@example.com"
          sip.outbound_proxy = "sip:proxy.example.com:5060"
          sip.credentials = { "username" => "alice", "password" => "secret" }
        end
      end

      agent = RSIP::Agent.new(config)
      execution_log = []

      # First handler raises an exception
      agent.on(:message_sent) do |_p|
        execution_log << :handler1_start
        raise StandardError, "Test error in handler 1"
      end

      # Second handler should still execute
      agent.on(:message_sent) do |_p|
        execution_log << :handler2_start
      end

      agent.send(:set_transport_sender, lambda { |_request| true })
      agent.start

      agent.send_message("sip:bob@example.com", "test")
      sleep 0.2

      agent.stop

      # Both handlers should have run despite exception
      expect(execution_log).to include(:handler1_start, :handler2_start)

      # Verify error was captured
      expect(agent.handler_errors.length).to be > 0
      expect(agent.handler_errors[0][:error]).to eq("StandardError")
      expect(agent.handler_errors[0][:message]).to eq("Test error in handler 1")
    end
  end

  describe "Multi-threaded agent usage" do
    it "safely handles start/stop from different threads" do
      config = RSIP::Agent::Configuration.build do |c|
        c.sip do |sip|
          sip.aor = "sip:alice@example.com"
          sip.outbound_proxy = "sip:proxy.example.com:5060"
          sip.credentials = { "username" => "alice", "password" => "secret" }
        end
      end

      agent = RSIP::Agent.new(config)
      agent.send(:set_transport_sender, lambda { |_request| true })

      # Start from main thread
      thread = agent.start
      expect(agent.running?).to be true

      # Stop from different thread
      stop_thread = Thread.new { agent.stop(1) }
      stop_thread.join

      expect(agent.running?).to be false
      expect(thread.alive?).to be false
    end

    it "safely registers handlers from multiple threads" do
      config = RSIP::Agent::Configuration.build do |c|
        c.sip do |sip|
          sip.aor = "sip:alice@example.com"
          sip.outbound_proxy = "sip:proxy.example.com:5060"
          sip.credentials = { "username" => "alice", "password" => "secret" }
        end
      end

      agent = RSIP::Agent.new(config)
      call_count = Mutex.new
      calls = []

      # Register handlers from multiple threads
      handler_threads = 5.times.map do |i|
        Thread.new do
          agent.on(:message_sent) do |_p|
            call_count.synchronize { calls << i }
          end
        end
      end

      handler_threads.each(&:join)

      # Emit event
      agent.emit(:message_sent, :id => "test", :to => "sip:bob@example.com")

      # All handlers should fire
      expect(calls.length).to eq(5)
    end
  end

  describe "Agent error handling and recovery" do
    it "continues processing after a message send fails" do
      config = RSIP::Agent::Configuration.build do |c|
        c.sip do |sip|
          sip.aor = "sip:alice@example.com"
          sip.outbound_proxy = "sip:proxy.example.com:5060"
          sip.credentials = { "username" => "alice", "password" => "secret" }
        end
      end

      agent = RSIP::Agent.new(config)
      results = []

      agent.on(:message_sent) { |p| results << [:sent, p[:id]] }
      agent.on(:message_failed) { |p| results << [:failed, p[:id]] }

      # First send succeeds, second fails, third succeeds
      send_count = 0
      agent.send(:set_transport_sender, lambda { |_request|
        send_count += 1
        send_count == 2 ? (raise "Test error") : true
      })

      agent.start

      id1 = agent.send_message("sip:bob1@example.com", "msg1")
      id2 = agent.send_message("sip:bob2@example.com", "msg2")
      id3 = agent.send_message("sip:bob3@example.com", "msg3")

      sleep 0.3
      agent.stop

      # Verify all messages were attempted
      expect(results.length).to eq(3)
      expect(results[0]).to eq([:sent, id1])
      expect(results[1]).to eq([:failed, id2])
      expect(results[2]).to eq([:sent, id3])
    end
  end

  describe "Configuration validation edge cases" do
    it "rejects invalid SIP URI schemes" do
      expect do
        RSIP::Agent::Configuration.build do |c|
          c.sip do |sip|
            sip.aor = "http://alice@example.com"
            sip.outbound_proxy = "sip:proxy.example.com:5060"
            sip.credentials = { "username" => "alice", "password" => "secret" }
          end
        end
      end.to raise_error(RSIP::SIPError, /must be a valid sip/)
    end

    it "rejects invalid port ranges" do
      expect do
        RSIP::Agent::Configuration.build do |c|
          c.sip do |sip|
            sip.aor = "sip:alice@example.com"
            sip.outbound_proxy = "sip:proxy.example.com:5060"
            sip.credentials = { "username" => "alice", "password" => "secret" }
          end
          c.transport do |t|
            t.bind_port = 99999
          end
        end
      end.to raise_error(RSIP::SIPError, /bind_port must be between/)
    end

    it "accepts valid minimal configuration" do
      config = RSIP::Agent::Configuration.build do |c|
        c.sip do |sip|
          sip.aor = "sip:alice@example.com"
          sip.outbound_proxy = "sip:proxy.example.com"
          sip.credentials = { "username" => "alice", "password" => "secret" }
        end
      end

      expect(config).to be_a(RSIP::Agent::Configuration)
      expect(config.sip.aor).to be_a(String)
      expect(config.transport.keep_alive).to eq(25)  # Default
    end
  end
end
