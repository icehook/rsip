# frozen_string_literal: true

require "spec_helper"

RSpec.describe RSIP::RegistrationSet do
  let(:aor) { "sip:alice@example.com" }
  let(:instance_id) { "urn:uuid:00000000-0000-0000-0000-000000000000" }

  describe ".new" do
    it "starts with no registered flows" do
      set = described_class.new(aor: aor, instance_id: instance_id)
      expect(set.flow_count).to eq(0)
      expect(set.active_flows).to be_empty
    end

    it "stores aor and instance_id" do
      set = described_class.new(aor: aor, instance_id: instance_id)
      expect(set.aor).to eq(aor)
      expect(set.instance_id).to eq(instance_id)
    end

    it "defaults max_flows to 2" do
      set = described_class.new(aor: aor, instance_id: instance_id)
      expect(set.max_flows).to eq(2)
    end

    it "accepts a custom max_flows" do
      set = described_class.new(aor: aor, instance_id: instance_id, max_flows: 5)
      expect(set.max_flows).to eq(5)
    end
  end

  describe "#next_reg_id" do
    it "returns 1 for the first call" do
      set = described_class.new(aor: aor, instance_id: instance_id)
      expect(set.next_reg_id).to eq(1)
    end

    it "increments monotonically" do
      set = described_class.new(aor: aor, instance_id: instance_id)
      expect(set.next_reg_id).to eq(1)
      expect(set.next_reg_id).to eq(2)
    end

    it "returns nil when at max_flows limit" do
      set = described_class.new(aor: aor, instance_id: instance_id, max_flows: 2)
      set.next_reg_id  # 1
      set.register_flow(1)
      set.next_reg_id  # 2
      set.register_flow(2)
      expect(set.next_reg_id).to be_nil
    end
  end

  describe "#register_flow" do
    it "adds a flow as active" do
      set = described_class.new(aor: aor, instance_id: instance_id)
      set.register_flow(1)
      expect(set.active_flows).to eq([1])
      expect(set.flow_count).to eq(1)
    end

    it "raises SIPError for duplicate reg-id" do
      set = described_class.new(aor: aor, instance_id: instance_id)
      set.register_flow(1)
      expect { set.register_flow(1) }.to raise_error(RSIP::SIPError, /already registered/)
    end

    it "limits concurrent active flows, not the numeric reg-id" do
      set = described_class.new(aor: aor, instance_id: instance_id, max_flows: 2)
      set.register_flow(4)
      set.register_flow(8)
      expect { set.register_flow(9) }.to raise_error(RSIP::SIPError, /capacity/)
      expect { set.register_flow(0) }.to raise_error(RSIP::SIPError, /positive/)
    end

    it "allocates a new id for a replacement after a failure and after restoration" do
      set = described_class.new(aor: aor, instance_id: instance_id, max_flows: 2)
      set.register_flow(set.next_reg_id) # 1
      set.register_flow(set.next_reg_id) # 2
      set.mark_flow_failed(1)
      set.register_flow(set.next_reg_id)
      expect(set.active_flows).to eq([2, 3])
      expect(set.failed_flows).to eq([1])

      restored = described_class.from_h(JSON.parse(JSON.dump(set.to_h)))
      restored.remove_flow(3)
      expect(restored.next_reg_id).to eq(4)
    end

    it "allocates above ids registered directly" do
      set = described_class.new(aor: aor, instance_id: instance_id)
      set.register_flow(7)
      expect(set.next_reg_id).to eq(8)
    end
  end

  describe "#mark_flow_failed" do
    it "marks an active flow as failed" do
      set = described_class.new(aor: aor, instance_id: instance_id)
      set.register_flow(1)
      set.mark_flow_failed(1)
      expect(set.active_flows).to be_empty
      expect(set.failed_flows).to eq([1])
    end

    it "raises SIPError for unregistered reg-id" do
      set = described_class.new(aor: aor, instance_id: instance_id)
      expect { set.mark_flow_failed(99) }.to raise_error(RSIP::SIPError, /not registered/)
    end
  end

  describe "#remove_flow" do
    it "removes a flow from the set" do
      set = described_class.new(aor: aor, instance_id: instance_id)
      set.register_flow(1)
      set.remove_flow(1)
      expect(set.flow_count).to eq(0)
      expect(set.active_flows).to be_empty
    end

    it "raises SIPError for unregistered reg-id" do
      set = described_class.new(aor: aor, instance_id: instance_id)
      expect { set.remove_flow(99) }.to raise_error(RSIP::SIPError, /not registered/)
    end
  end

  describe "#reachable?" do
    it "returns true when at least one flow is active" do
      set = described_class.new(aor: aor, instance_id: instance_id)
      expect(set).not_to be_reachable
      set.register_flow(1)
      expect(set).to be_reachable
    end

    it "returns false when all flows are failed" do
      set = described_class.new(aor: aor, instance_id: instance_id)
      set.register_flow(1)
      set.mark_flow_failed(1)
      expect(set).not_to be_reachable
    end
  end

  describe "#flow_count" do
    it "returns the total number of registered flows (active + failed)" do
      set = described_class.new(aor: aor, instance_id: instance_id, max_flows: 5)
      set.register_flow(1)
      set.register_flow(2)
      set.mark_flow_failed(2)
      set.register_flow(3)
      expect(set.flow_count).to eq(3)
    end
  end

  # -----------------------------------------------------------------------
  # to_h / from_h round-trip
  # -----------------------------------------------------------------------

  describe "#to_h" do
    it "returns a Hash with String keys" do
      set = described_class.new(aor: aor, instance_id: instance_id)
      expect(set.to_h.keys).to all(be_a(String))
    end

    it "includes version 1" do
      set = described_class.new(aor: aor, instance_id: instance_id)
      expect(set.to_h["version"]).to eq(1)
    end

    it "serializes registered_flows with string keys and values" do
      set = described_class.new(aor: aor, instance_id: instance_id)
      set.register_flow(1)
      set.mark_flow_failed(1)
      set.register_flow(2)
      h = set.to_h
      expect(h["registered_flows"]).to eq("1" => "failed", "2" => "active")
    end

    it "round-trips through from_h" do
      set = described_class.new(aor: aor, instance_id: instance_id, max_flows: 3)
      set.register_flow(1)
      set.register_flow(2)
      set.mark_flow_failed(2)
      h = set.to_h
      restored = described_class.from_h(h)
      expect(restored.aor).to eq(set.aor)
      expect(restored.instance_id).to eq(set.instance_id)
      expect(restored.max_flows).to eq(set.max_flows)
      expect(restored.active_flows).to eq(set.active_flows)
      expect(restored.failed_flows).to eq(set.failed_flows)
      expect(restored.flow_count).to eq(set.flow_count)
      expect(restored.reachable?).to eq(set.reachable?)
    end
  end
end