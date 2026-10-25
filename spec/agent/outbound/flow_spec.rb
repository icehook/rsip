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
require "rsip/outbound/flow"

describe RSIP::Outbound::Flow do
  it "generates unique flow tokens" do
    a = described_class.new(:transport => :tcp, :remote_host => "1.2.3.4", :remote_port => 5060)
    b = described_class.new(:transport => :tcp, :remote_host => "1.2.3.4", :remote_port => 5060)

    a.token.should_not == b.token
    a.token.should =~ /\Aflow-[0-9a-f]{32}\z/
    b.token.should =~ /\Aflow-[0-9a-f]{32}\z/
  end

  it "tracks transport, remote address and timestamps" do
    flow = described_class.new(:transport => :udp, :remote_host => "203.0.113.10", :remote_port => 5080)

    flow.transport.should == :udp
    flow.remote_host.should == "203.0.113.10"
    flow.remote_port.should == 5080
    flow.created_at.should_not be_nil
    flow.last_activity_at.should_not be_nil
  end

  it "updates last activity on touch" do
    flow = described_class.new(:transport => :tcp, :remote_host => "203.0.113.10", :remote_port => 5080)
    before = flow.last_activity_at

    sleep 0.001
    flow.touch!

    flow.last_activity_at.should > before
  end

  it "marks flow as failed on connection drop" do
    flow = described_class.new(:transport => :wss, :remote_host => "203.0.113.10", :remote_port => 443)

    flow.active?.should == true
    flow.failed?.should == false

    flow.mark_failed!("connection reset")

    flow.failed?.should == true
    flow.active?.should == false
    flow.failure_reason.should == "connection reset"
  end
end
