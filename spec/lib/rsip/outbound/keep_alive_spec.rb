# frozen_string_literal: true

require "spec_helper"

RSpec.describe RSIP::Outbound::KeepAlive do
  # ---------------------------------------------------------------------------
  # to_h
  # ---------------------------------------------------------------------------

  describe "#to_h" do
    subject(:hash) do
      ka = RSIP::Outbound::KeepAlive.new(
        transport: :tcp,
        interval_s: 30,
        idle_threshold_s: 60,
        enabled: true
      )
      ka.to_h
    end

    it "returns a Hash" do
      expect(hash).to be_a(Hash)
    end

    it "includes version" do
      expect(hash["version"]).to eq(1)
    end

    it "includes transport as string" do
      expect(hash["transport"]).to eq("tcp")
    end

    it "includes interval_s" do
      expect(hash["interval_s"]).to eq(30)
    end

    it "includes idle_threshold_s" do
      expect(hash["idle_threshold_s"]).to eq(60)
    end

    it "includes enabled" do
      expect(hash["enabled"]).to eq(true)
    end

    it "includes pending_transactions" do
      expect(hash["pending_transactions"]).to eq(0)
    end

    it "includes last_sent_at as nil initially" do
      expect(hash["last_sent_at"]).to be_nil
    end

    it "reflects state after transactions" do
      ka = RSIP::Outbound::KeepAlive.new(transport: :tcp)
      ka.transaction_started
      ka.transaction_started
      ka.transaction_finished
      h = ka.to_h
      expect(h["pending_transactions"]).to eq(1)
    end

    it "round-trips through the options hash constructor" do
      ka = RSIP::Outbound::KeepAlive.new(
        transport: :tcp,
        interval_s: 15,
        enabled: false
      )
      h = ka.to_h
      restored = RSIP::Outbound::KeepAlive.new(h)
      expect(restored.transport).to eq(ka.transport)
      expect(restored.interval_s).to eq(ka.interval_s)
      expect(restored.enabled?).to eq(false)
    end

    it "round-trips pending_transactions and last_sent_at" do
      now = Time.now
      ka = RSIP::Outbound::KeepAlive.new(transport: :tcp, last_sent_at: now)
      ka.transaction_started
      ka.transaction_started
      ka.transaction_finished

      h = ka.to_h
      expect(h["pending_transactions"]).to eq(1)
      expect(h["last_sent_at"]).to be_a(Integer)

      restored = RSIP::Outbound::KeepAlive.new(h)
      expect(restored.pending_transactions).to eq(ka.pending_transactions)
      # tick with a recent time should not fire immediately since last_sent_at was preserved
      expect(restored.tick(now + 1)).to eq([])
    end
  end
end