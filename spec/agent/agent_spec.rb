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

describe RSIP::Agent do
  it "run blocks until stop is called from another thread" do
    agent = described_class.new
    done = false

    runner = Thread.new do
      agent.run
      done = true
    end

    sleep 0.05
    done.should == false
    agent.running?.should == true

    agent.stop
    runner.join

    done.should == true
    agent.running?.should == false
  end

  it "start is non-blocking and returns background thread" do
    agent = described_class.new

    thread = agent.start

    thread.should be_a(Thread)
    thread.alive?.should == true
    agent.running?.should == true

    agent.stop
  end

  it "stop is safe to call multiple times" do
    agent = described_class.new

    agent.start
    agent.stop
    agent.stop

    agent.running?.should == false
  end

  it "start is idempotent while already running" do
    agent = described_class.new

    a = agent.start
    b = agent.start

    a.should == b
    agent.stop
  end

  it "registers and dispatches event handlers with args" do
    agent = described_class.new
    received = nil

    agent.on(:message_sent) do |payload|
      received = payload
    end

    agent.emit(:message_sent, :id => "m-1")

    received.should == { :id => "m-1" }
  end

  it "runs multiple handlers for same event in registration order" do
    agent = described_class.new
    sequence = []

    agent.on(:registered) { sequence << :first }
    agent.on(:registered) { sequence << :second }

    agent.emit(:registered)
    sequence.should == %i[first second]
  end

  it "catches handler exceptions without crashing dispatch" do
    agent = described_class.new
    sequence = []

    agent.on(:message_failed) do
      sequence << :before_error
      raise "boom"
    end

    agent.on(:message_failed) do
      sequence << :after_error
    end

    agent.emit(:message_failed)

    sequence.should == %i[before_error after_error]
    agent.handler_errors.length.should == 1
    agent.handler_errors.first[:message].should == "boom"
  end

  it "dispatches async events in agent runner thread" do
    agent = described_class.new
    callback_thread = nil

    agent.on(:transport_up) do
      callback_thread = Thread.current
    end

    runner = agent.start
    agent.emit_async(:transport_up)

    timeout_at = Time.now + 1
    while callback_thread.nil? && Time.now < timeout_at
      sleep 0.01
    end

    callback_thread.should == runner
    agent.stop
  end

  it "send_message returns message id and emits message_sent" do
    config = RSIP::Agent::Configuration.build do |c|
      c.sip do |sip|
        sip.aor = "sip:alice@example.com"
        sip.outbound_proxy = "sip:proxy.example.com"
        sip.credentials = { "username" => "alice", "password" => "secret" }
      end
    end

    agent = described_class.new(config)
    agent.send(:set_transport_sender, lambda { |_request| true })

    sent = nil
    agent.on(:message_sent) { |payload| sent = payload }

    agent.start
    message_id = agent.send_message("sip:bob@example.com", "hello", :content_type => "text/plain")

    timeout_at = Time.now + 1
    while sent.nil? && Time.now < timeout_at
      sleep 0.01
    end

    message_id.should =~ /\Amsg-\d+-[0-9a-f]{8}\z/
    sent[:id].should == message_id
    sent[:to].should == "sip:bob@example.com"
    agent.stop
  end

  it "emits message_failed when sender raises" do
    agent = described_class.new
    agent.send(:set_transport_sender, lambda { |_request| raise "transport down" })

    failed = nil
    agent.on(:message_failed) { |payload| failed = payload }

    agent.start
    message_id = agent.send_message("sip:bob@example.com", "hello")

    timeout_at = Time.now + 1
    while failed.nil? && Time.now < timeout_at
      sleep 0.01
    end

    failed[:id].should == message_id
    failed[:error].should == "transport down"
    agent.stop
  end
end
