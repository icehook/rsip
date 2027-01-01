require "spec_helper"
require "ostruct"

RSpec.describe RSIP::Proxy::CancelGenerator do
  # ---------------------------------------------------------------------------
  # Helpers
  # ---------------------------------------------------------------------------

  def invite_with_branch(branch)
    [
      "INVITE sip:bob@biloxi.com SIP/2.0",
      "Via: SIP/2.0/UDP pc33.atlanta.com;branch=#{branch}",
      "Max-Forwards: 70",
      "To: Bob <sip:bob@biloxi.com>",
      "From: Alice <sip:alice@atlanta.com>;tag=1928301774",
      "Call-ID: a84b4c76e66710@pc33.atlanta.com",
      "CSeq: 314159 INVITE",
      "Contact: <sip:alice@pc33.atlanta.com>",
      "Content-Length: 0",
      "",
      ""
    ].join("\r\n")
  end

  let(:branch1) { "z9hG4bK-branch1" }
  let(:branch2) { "z9hG4bK-branch2" }

  let(:req1) { RSIP::Message.parse(invite_with_branch(branch1)) }
  let(:req2) { RSIP::Message.parse(invite_with_branch(branch2)) }
  let(:forwarded_requests) { [req1, req2] }

  # ---------------------------------------------------------------------------
  # Tests
  # ---------------------------------------------------------------------------

  describe "#generate_cancels" do
    context "when no branches are completed" do
      let(:ctx) { OpenStruct.new(:completed_branches => []) }

      it "returns a CANCEL for every forwarded request" do
        cancels = described_class.generate_cancels(ctx, :forwarded_requests => forwarded_requests)
        expect(cancels.length).to eq(2)
      end

      it "returns SIPRequest objects with method CANCEL" do
        cancels = described_class.generate_cancels(ctx, :forwarded_requests => forwarded_requests)
        cancels.each do |cancel|
          expect(cancel).to be_a(RSIP::Message::SIPRequest)
          expect(cancel.heading[:method]).to eq("CANCEL")
        end
      end
    end

    context "when one branch is already completed" do
      let(:ctx) { OpenStruct.new(:completed_branches => [branch1]) }

      it "returns a CANCEL only for the pending branch" do
        cancels = described_class.generate_cancels(ctx, :forwarded_requests => forwarded_requests)
        expect(cancels.length).to eq(1)
      end

      it "builds the CANCEL from the pending forwarded request" do
        cancels = described_class.generate_cancels(ctx, :forwarded_requests => forwarded_requests)
        cancel = cancels.first
        top_via = cancel.headers_by_key("via").first
        expect(top_via.value.to_s).to include(branch2)
      end
    end

    it "cancels the pending sibling but not the branch that sent a 2xx" do
      ctx = RSIP::Proxy::ResponseContext.new(req1, target_count: 2)
      ctx.add_response(req1.build_sip_response(200))

      cancels = described_class.generate_cancels(ctx, :forwarded_requests => forwarded_requests)

      expect(cancels.map(&:transaction_id)).to eq([req2.transaction_id])
    end

    context "when all branches are completed" do
      let(:ctx) { OpenStruct.new(:completed_branches => [branch1, branch2]) }

      it "returns an empty array" do
        cancels = described_class.generate_cancels(ctx, :forwarded_requests => forwarded_requests)
        expect(cancels).to be_empty
      end
    end

    context "when forwarded_requests is empty" do
      let(:ctx) { OpenStruct.new(:completed_branches => []) }

      it "returns an empty array" do
        cancels = described_class.generate_cancels(ctx, :forwarded_requests => [])
        expect(cancels).to be_empty
      end
    end
  end
end
