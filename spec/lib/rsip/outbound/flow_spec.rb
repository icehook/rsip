# frozen_string_literal: true

require "spec_helper"

RSpec.describe RSIP::Outbound::Flow do
  # ---------------------------------------------------------------------------
  # to_h
  # ---------------------------------------------------------------------------

  describe "#to_h" do
    subject(:hash) do
      flow = RSIP::Outbound::Flow.new(
        token: "flow-test123",
        transport: :tcp,
        remote_host: "10.0.0.1",
        remote_port: 5060
      )
      flow.to_h
    end

    it "returns a Hash" do
      expect(hash).to be_a(Hash)
    end

    it "includes version" do
      expect(hash["version"]).to eq(1)
    end

    it "includes token" do
      expect(hash["token"]).to eq("flow-test123")
    end

    it "includes transport as string" do
      expect(hash["transport"]).to eq("tcp")
    end

    it "includes remote_host" do
      expect(hash["remote_host"]).to eq("10.0.0.1")
    end

    it "includes remote_port as Integer" do
      expect(hash["remote_port"]).to eq(5060)
    end

    it "includes created_at and last_activity_at as epoch integers" do
      expect(hash["created_at"]).to be_a(Integer)
      expect(hash["last_activity_at"]).to be_a(Integer)
    end

    it "includes failed as false initially" do
      expect(hash["failed"]).to eq(false)
    end

    it "includes failure_reason as nil initially" do
      expect(hash["failure_reason"]).to be_nil
    end

    it "reflects failure state after mark_failed!" do
      flow = RSIP::Outbound::Flow.new(
        token: "flow-fail",
        transport: :udp,
        remote_host: "10.0.0.2",
        remote_port: 5060
      )
      flow.mark_failed!("connection refused")
      h = flow.to_h
      expect(h["failed"]).to eq(true)
      expect(h["failure_reason"]).to eq("connection refused")
    end

    it "round-trips through the options hash constructor" do
      flow = RSIP::Outbound::Flow.new(
        token: "flow-rt",
        transport: :tcp,
        remote_host: "10.0.0.3",
        remote_port: 5062,
        now: Time.at(1_700_000_000)
      )
      flow.touch!(Time.at(1_700_000_020))
      flow.mark_failed!("connection reset")

      restored = RSIP::Outbound::Flow.new(JSON.parse(JSON.dump(flow.to_h)))
      expect(restored.token).to eq(flow.token)
      expect(restored.transport).to eq(flow.transport)
      expect(restored.remote_host).to eq(flow.remote_host)
      expect(restored.remote_port).to eq(flow.remote_port)
      expect(restored.created_at).to eq(flow.created_at)
      expect(restored.last_activity_at).to eq(flow.last_activity_at)
      expect(restored).to be_failed
      expect(restored.failure_reason).to eq("connection reset")
    end
  end
end