# frozen_string_literal: true

require "spec_helper"

RSpec.describe RSIP::Subscription do
  # Result accessor helper used across tests
  let(:result) { nil }

  # ---------------------------------------------------------------------------
  # Factory methods
  # ---------------------------------------------------------------------------

  describe ".create" do
    it "creates a subscription in :active state" do
      sub = described_class.create(event: "presence", expires: 3600)
      expect(sub.state).to eq(:active)
      expect(sub).to be_active
      expect(sub).not_to be_pending
      expect(sub).not_to be_terminated
    end

    it "stores event package name" do
      sub = described_class.create(event: "presence")
      expect(sub.event).to eq("presence")
    end

    it "stores optional event_id" do
      sub = described_class.create(event: "dialog", event_id: "abc123")
      expect(sub.event_id).to eq("abc123")
    end

    it "stores optional expires" do
      sub = described_class.create(event: "presence", expires: 1800)
      expect(sub.expires).to eq(1800)
    end

    it "generates a composite id" do
      sub = described_class.create(event: "dialog", event_id: "abc123")
      expect(sub.id).to eq("dialog:abc123")
    end

    it "uses event as id when no event_id is present" do
      sub = described_class.create(event: "presence")
      expect(sub.id).to eq("presence")
    end
  end

  describe ".create_pending" do
    it "creates a subscription in :pending state" do
      sub = described_class.create_pending(event: "presence")
      expect(sub.state).to eq(:pending)
      expect(sub).to be_pending
    end
  end

  # ---------------------------------------------------------------------------
  # subscribe_request
  # ---------------------------------------------------------------------------

  describe "#subscribe_request" do
    context "active subscription, positive expires (refresh)" do
      let(:sub) { described_class.create(event: "presence", expires: 3600) }

      it "stays in :active and returns accept action" do
        result = sub.subscribe_request(expires: 1800)
        expect(result.state).to eq(:active)
        expect(result.actions).to include(hash_including(type: :accept))
      end

      it "updates the expires value" do
        sub.subscribe_request(expires: 120)
        expect(sub.expires).to eq(120)
      end
    end

    context "active subscription, expires=0 (termination)" do
      let(:sub) { described_class.create(event: "presence", expires: 3600) }

      it "moves to :terminated" do
        result = sub.subscribe_request(expires: 0)
        expect(result.state).to eq(:terminated)
      end

      it "returns accept action" do
        result = sub.subscribe_request(expires: 0)
        expect(result.actions).to include(type: :accept)
      end

      it "clears the expires" do
        sub.subscribe_request(expires: 0)
        expect(sub.expires).to be_nil
      end
    end

    context "pending subscription with refresh" do
      let(:sub) { described_class.create_pending(event: "presence", expires: 3600) }

      it "stays in :pending and returns accept" do
        result = sub.subscribe_request(expires: 7200)
        expect(result.state).to eq(:pending)
        expect(result.actions).to include(hash_including(type: :accept))
      end
    end

    context "terminated subscription" do
      let(:sub) { described_class.create(event: "presence") }

      before { sub.subscribe_request(expires: 0) }

      it "returns empty actions" do
        result = sub.subscribe_request(expires: 1800)
        expect(result.actions).to be_empty
      end

      it "stays terminated" do
        expect(sub.state).to eq(:terminated)
      end
    end
  end

  # ---------------------------------------------------------------------------
  # notify_request
  # ---------------------------------------------------------------------------

  describe "#notify_request" do
    context "active subscription, subscription-state: active" do
      let(:sub) { described_class.create(event: "presence", expires: 3600) }

      it "stays in :active" do
        result = sub.notify_request(subscription_state: "active")
        expect(result.state).to eq(:active)
      end

      it "forwards to subscriber" do
        result = sub.notify_request(subscription_state: "active")
        expect(result.actions).to include(type: :forward_to_subscriber)
      end

      it "updates expires from Subscription-State parameter" do
        sub.notify_request(subscription_state: "active", expires: 7200)
        expect(sub.expires).to eq(7200)
      end
    end

    context "active subscription, subscription-state: pending" do
      let(:sub) { described_class.create(event: "presence") }

      it "transitions to :pending" do
        result = sub.notify_request(subscription_state: "pending")
        expect(result.state).to eq(:pending)
      end
    end

    context "active subscription, subscription-state: terminated" do
      let(:sub) { described_class.create(event: "presence") }

      it "transitions to :terminated" do
        result = sub.notify_request(subscription_state: "terminated")
        expect(result.state).to eq(:terminated)
      end

      it "clears expires" do
        sub.notify_request(subscription_state: "terminated")
        expect(sub.expires).to be_nil
      end

      it "forwards to subscriber" do
        result = sub.notify_request(subscription_state: "terminated")
        expect(result.actions).to include(type: :forward_to_subscriber)
      end
    end

    context "terminated subscription" do
      let(:sub) { described_class.create(event: "presence") }

      before { sub.subscribe_request(expires: 0) }

      it "returns empty actions" do
        result = sub.notify_request(subscription_state: "active")
        expect(result.actions).to be_empty
      end
    end
  end

  # ---------------------------------------------------------------------------
  # expire
  # ---------------------------------------------------------------------------

  describe "#expire" do
    context "active subscription" do
      let(:sub) { described_class.create(event: "presence", expires: 3600) }

      it "transitions to :terminated" do
        result = sub.expire
        expect(result.state).to eq(:terminated)
      end

      it "returns send_timeout_notify action with prev_state" do
        result = sub.expire
        expect(result.actions).to include(
          type: :send_timeout_notify, prev_state: :active
        )
      end

      it "clears expires" do
        sub.expire
        expect(sub.expires).to be_nil
      end
    end

    context "pending subscription" do
      let(:sub) { described_class.create_pending(event: "presence") }

      it "transitions to :terminated" do
        result = sub.expire
        expect(result.state).to eq(:terminated)
      end

      it "reports prev_state: :pending" do
        result = sub.expire
        expect(result.actions).to include(
          type: :send_timeout_notify, prev_state: :pending
        )
      end
    end

    context "terminated subscription" do
      let(:sub) { described_class.create(event: "presence") }

      before { sub.subscribe_request(expires: 0) }

      it "returns empty actions" do
        result = sub.expire
        expect(result.actions).to be_empty
      end
    end
  end

  # ---------------------------------------------------------------------------
  # event_header
  # ---------------------------------------------------------------------------

  describe "#event_header" do
    it "returns bare event name when no event_id" do
      sub = described_class.create(event: "presence")
      expect(sub.event_header).to eq("presence")
    end

    it "includes event_id parameter when present" do
      sub = described_class.create(event: "dialog", event_id: "abc123")
      expect(sub.event_header).to eq("dialog;id=abc123")
    end
  end

  # ---------------------------------------------------------------------------
  # State predicates
  # ---------------------------------------------------------------------------

  describe "state predicates" do
    it "active? returns true for :active" do
      expect(described_class.create(event: "presence")).to be_active
    end

    it "pending? returns true for :pending" do
      expect(described_class.create_pending(event: "presence")).to be_pending
    end

    it "terminated? returns true after expire" do
      sub = described_class.create(event: "presence")
      sub.expire
      expect(sub).to be_terminated
    end
  end

  # ---------------------------------------------------------------------------
  # State validation
  # ---------------------------------------------------------------------------

  describe "initialization with invalid state" do
    it "raises SIPError" do
      expect do
        described_class.new(state: :invalid, event: "presence")
      end.to raise_error(RSIP::SIPError, /Invalid Subscription state/)
    end
  end
end
