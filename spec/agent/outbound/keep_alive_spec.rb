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
require "rsip/outbound/keep_alive"

describe RSIP::Outbound::KeepAlive do
  it "sends CRLF at default 25 second interval" do
    keep_alive = described_class.new(:transport => :tcp)

    t0 = Time.at(0)
    keep_alive.tick(t0).should == []

    keep_alive.tick(Time.at(24)).should == []
    actions = keep_alive.tick(Time.at(25))

    actions.length.should == 1
    actions.first[:type].should == :send_keep_alive
    actions.first[:payload].should == "\r\n\r\n"
  end

  it "is disabled for UDP" do
    keep_alive = described_class.new(:transport => :udp)

    keep_alive.enabled?.should == false
    keep_alive.tick(Time.at(100)).should == []
  end

  it "fires before idle threshold when interval is below threshold" do
    keep_alive = described_class.new(:transport => :tcp, :interval_s => 25, :idle_threshold_s => 60)

    keep_alive.safe_for_idle_timeout?.should == true
  end

  it "does not fire with pending transactions" do
    keep_alive = described_class.new(:transport => :wss, :interval_s => 5)

    keep_alive.tick(Time.at(0))
    keep_alive.transaction_started

    keep_alive.tick(Time.at(6)).should == []

    keep_alive.transaction_finished
    keep_alive.tick(Time.at(12)).first[:type].should == :send_keep_alive
  end
end
