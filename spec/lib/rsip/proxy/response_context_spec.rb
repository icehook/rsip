require "spec_helper"

RSpec.describe RSIP::Proxy::ResponseContext do
  def make_response(status)
    RSIP::Message::SIPResponse.build("2.0", status, [])
  end

  describe "#initialize" do
    it "starts with empty responses and completed_branches" do
      ctx = described_class.new(nil)
      expect(ctx.responses).to eq([])
      expect(ctx.completed_branches).to eq([])
    end
  end

  describe "#add_response" do
    it "returns :forward_immediately for a 2xx response" do
      ctx = described_class.new(nil)
      expect(ctx.add_response(make_response(200))).to eq(:forward_immediately)
    end

    it "returns :forward_immediately for a first 1xx response" do
      ctx = described_class.new(nil)
      expect(ctx.add_response(make_response(180))).to eq(:forward_immediately)
    end

    it "returns :absorb for a second 1xx on the same unnamed branch" do
      ctx = described_class.new(nil)
      ctx.add_response(make_response(180))
      expect(ctx.add_response(make_response(183))).to eq(:absorb)
    end

    it "returns :select_best for a 4xx when all branches have responded" do
      ctx = described_class.new(nil, target_count: 1)
      expect(ctx.add_response(make_response(404))).to eq(:select_best)
    end

    it "returns :absorb for a 4xx when not all branches have responded" do
      ctx = described_class.new(nil, target_count: 2)
      expect(ctx.add_response(make_response(404))).to eq(:absorb)
    end

    it "stores each response in the responses array" do
      ctx = described_class.new(nil)
      r1 = make_response(180)
      r2 = make_response(200)
      ctx.add_response(r1)
      ctx.add_response(r2)
      expect(ctx.responses).to eq([r1, r2])
    end
  end

  describe "#best_final" do
    it "returns nil when no final responses have been received" do
      ctx = described_class.new(nil)
      ctx.add_response(make_response(180))
      expect(ctx.best_final).to be_nil
    end

    it "returns 6xx when both 6xx and 4xx are present" do
      ctx = described_class.new(nil, target_count: 2)
      ctx.add_response(make_response(404))
      ctx.add_response(make_response(600))
      expect(ctx.best_final.status_code).to eq(600)
    end

    it "returns lowest code within the same class" do
      ctx = described_class.new(nil, target_count: 2)
      ctx.add_response(make_response(486))
      ctx.add_response(make_response(404))
      expect(ctx.best_final.status_code).to eq(404)
    end

    it "prefers 3xx over 4xx when both are present" do
      ctx = described_class.new(nil, target_count: 2)
      ctx.add_response(make_response(404))
      ctx.add_response(make_response(301))
      expect(ctx.best_final.status_code).to eq(301)
    end
  end

  describe "#all_branches_responded?" do
    it "returns false initially" do
      ctx = described_class.new(nil, target_count: 2)
      expect(ctx.all_branches_responded?).to be(false)
    end

    it "returns true when target_count final responses have been received" do
      ctx = described_class.new(nil, target_count: 1)
      ctx.add_response(make_response(404))
      expect(ctx.all_branches_responded?).to be(true)
    end

    it "returns false when fewer than target_count finals have been received" do
      ctx = described_class.new(nil, target_count: 2)
      ctx.add_response(make_response(404))
      expect(ctx.all_branches_responded?).to be(false)
    end

    it "deduplicates named branches" do
      ctx = described_class.new(nil, target_count: 2)
      ctx.add_response(make_response(404), branch: "z9hG4bK1")
      # same branch retransmitting should not count again
      ctx.add_response(make_response(404), branch: "z9hG4bK1")
      expect(ctx.all_branches_responded?).to be(false)
    end

    it "returns true when two distinct named branches both complete" do
      ctx = described_class.new(nil, target_count: 2)
      ctx.add_response(make_response(404), branch: "z9hG4bK1")
      ctx.add_response(make_response(486), branch: "z9hG4bK2")
      expect(ctx.all_branches_responded?).to be(true)
    end
  end

  describe "#two_xx_forwarded?" do
    it "returns false before any 2xx response" do
      ctx = described_class.new(nil)
      expect(ctx.two_xx_forwarded?).to be(false)
    end

    it "returns true after a 2xx response is received" do
      ctx = described_class.new(nil)
      ctx.add_response(make_response(200))
      expect(ctx.two_xx_forwarded?).to be(true)
    end
  end
end
