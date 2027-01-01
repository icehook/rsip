# frozen_string_literal: true

require "spec_helper"

RSpec.describe RSIP::ReferSubscription do
  describe ".create" do
    it "creates a subscription in :active state" do
      sub = described_class.create(
        refer_call_id: "ref1@example.com",
        refer_to: "sip:carol@example.com"
      )
      expect(sub.state).to eq(:active)
      expect(sub).to be_active
      expect(sub).not_to be_terminated
    end

    it "stores the refer-to URI" do
      sub = described_class.create(
        refer_call_id: "ref1@example.com",
        refer_to: "sip:carol@example.com"
      )
      expect(sub.refer_to).to eq("sip:carol@example.com")
    end

    it "stores the refer_call_id as event package identifier" do
      sub = described_class.create(
        refer_call_id: "ref1@example.com",
        refer_to: "sip:carol@example.com"
      )
      expect(sub.refer_call_id).to eq("ref1@example.com")
    end

    it "stores optional expires" do
      sub = described_class.create(
        refer_call_id: "ref1@example.com",
        refer_to: "sip:carol@example.com",
        expires: 300
      )
      expect(sub.expires).to eq(300)
    end
  end

  describe "#accepted!" do
    it "stays in :active when called on an active subscription" do
      sub = described_class.create(
        refer_call_id: "ref1@example.com",
        refer_to: "sip:carol@example.com"
      )
      sub.accepted!
      expect(sub).to be_active
    end

    it "raises SIPError when called on a terminated subscription" do
      sub = described_class.create(
        refer_call_id: "ref1@example.com",
        refer_to: "sip:carol@example.com"
      )
      sub.done!
      expect { sub.accepted! }.to raise_error(RSIP::SIPError, /terminated/)
    end
  end

  describe "#done!" do
    it "transitions to :terminated" do
      sub = described_class.create(
        refer_call_id: "ref1@example.com",
        refer_to: "sip:carol@example.com"
      )
      sub.done!
      expect(sub).to be_terminated
      expect(sub).not_to be_active
    end

    it "is idempotent" do
      sub = described_class.create(
        refer_call_id: "ref1@example.com",
        refer_to: "sip:carol@example.com"
      )
      sub.done!
      sub.done!
      expect(sub).to be_terminated
    end
  end

  describe "#event_header" do
    it "correlates separate REFERs sharing a Call-ID by their CSeq numbers" do
      events = [42, 43].map do |cseq|
        described_class.create(
          refer_call_id: "abc123@example.com",
          refer_to: "sip:carol@example.com",
          refer_cseq: cseq
        ).event_header
      end

      expect(events).to eq(["refer;id=42", "refer;id=43"])
    end

    it "returns bare 'refer' when only the Call-ID is available" do
      sub = described_class.create(
        refer_call_id: "abc123@example.com",
        refer_to: "sip:carol@example.com"
      )
      expect(sub.event_header).to eq("refer")
    end

    it "rejects values that are not CSeq numbers" do
      expect do
        described_class.create(
          refer_call_id: "abc123@example.com",
          refer_to: "sip:carol@example.com",
          refer_cseq: "42 REFER"
        )
      end.to raise_error(ArgumentError, /CSeq/)
    end
  end

  describe "#notify_data" do
    it "generates sipfrag body with status code and reason" do
      sub = described_class.create(
        refer_call_id: "ref1@example.com",
        refer_to: "sip:carol@example.com"
      )
      data = sub.notify_data(200, "OK")
      expect(data).to eq("SIP/2.0 200 OK\r\n")
    end

    it "generates sipfrag body with status code but no reason" do
      sub = described_class.create(
        refer_call_id: "ref1@example.com",
        refer_to: "sip:carol@example.com"
      )
      data = sub.notify_data(486)
      expect(data).to eq("SIP/2.0 486 Busy Here\r\n")
    end

    it "defaults to the provisional 100 Trying status" do
      sub = described_class.create(
        refer_call_id: "ref1@example.com",
        refer_to: "sip:carol@example.com"
      )
      data = sub.notify_data
      expect(data).to eq("SIP/2.0 100 Trying\r\n")
    end
  end

  describe "#subscription_state_header" do
    it "returns active with expires when subscription is active" do
      sub = described_class.create(
        refer_call_id: "ref1@example.com",
        refer_to: "sip:carol@example.com",
        expires: 300
      )
      expect(sub.subscription_state_header).to eq("active;expires=300")
    end

    it "returns bare active when no expires is set" do
      sub = described_class.create(
        refer_call_id: "ref1@example.com",
        refer_to: "sip:carol@example.com"
      )
      expect(sub.subscription_state_header).to eq("active")
    end

    it "returns terminated with reason when terminated" do
      sub = described_class.create(
        refer_call_id: "ref1@example.com",
        refer_to: "sip:carol@example.com"
      )
      sub.done!
      expect(sub.subscription_state_header("noresource")).to eq("terminated;reason=noresource")
    end

    it "returns bare terminated when no reason is given" do
      sub = described_class.create(
        refer_call_id: "ref1@example.com",
        refer_to: "sip:carol@example.com"
      )
      sub.done!
      expect(sub.subscription_state_header).to eq("terminated")
    end
  end

  describe ".suppressed?" do
    it "returns true when Refer-Sub header is false" do
      raw = "REFER sip:bob@example.com SIP/2.0\r\n" \
            "Refer-Sub: false\r\n" \
            "Content-Length: 0\r\n\r\n"
      req = RSIP::Message.parse(raw)
      expect(described_class.suppressed?(req)).to be(true)
    end

    it "returns false when Refer-Sub header is true" do
      raw = "REFER sip:bob@example.com SIP/2.0\r\n" \
            "Refer-Sub: true\r\n" \
            "Content-Length: 0\r\n\r\n"
      req = RSIP::Message.parse(raw)
      expect(described_class.suppressed?(req)).to be(false)
    end

    it "returns false when no Refer-Sub header is present" do
      raw = "REFER sip:bob@example.com SIP/2.0\r\nContent-Length: 0\r\n\r\n"
      req = RSIP::Message.parse(raw)
      expect(described_class.suppressed?(req)).to be(false)
    end
  end

  describe "state validation" do
    it "raises SIPError for invalid state on initialize" do
      expect do
        described_class.new(
          refer_call_id: "bad",
          refer_to: "sip:bad@example.com",
          state: :invalid
        )
      end.to raise_error(RSIP::SIPError, /Invalid ReferSubscription state/)
    end
  end

  # ---------------------------------------------------------------------------
  # to_h
  # ---------------------------------------------------------------------------

  describe "#to_h" do
    subject(:hash) do
      sub = RSIP::ReferSubscription.create(
        refer_call_id: "Y1T2nL3",
        refer_to: "sip:carol@chipmantown.com",
        referrer_call_id: "A2T1h3",
        expires: 300
      )
      sub.to_h
    end

    it "returns a Hash" do
      expect(hash).to be_a(Hash)
    end

    it "includes version" do
      expect(hash["version"]).to eq(1)
    end

    it "includes state as string" do
      expect(hash["state"]).to eq("active")
    end

    it "includes refer_to" do
      expect(hash["refer_to"]).to eq("sip:carol@chipmantown.com")
    end

    it "includes refer_call_id" do
      expect(hash["refer_call_id"]).to eq("Y1T2nL3")
    end

    it "includes referrer_call_id" do
      expect(hash["referrer_call_id"]).to eq("A2T1h3")
    end

    it "includes expires" do
      expect(hash["expires"]).to eq(300)
    end

    it "preserves REFER correlation through a JSON state round-trip" do
      sub = described_class.create(
        refer_call_id: "X",
        refer_to: "sip:b@x.com",
        referrer_call_id: "Y",
        refer_cseq: 42,
        expires: 600
      ).done!
      h = JSON.parse(JSON.dump(sub.to_h))
      restored = described_class.from_h(h)

      expect(h["refer_cseq"]).to eq(42)
      expect(restored.to_h).to eq(h)
      expect(restored.event_header).to eq("refer;id=42")
    end

    it "restores legacy state without using its Call-ID for correlation" do
      restored = described_class.from_h(hash.reject { |key, _value| key == "refer_cseq" })

      expect(restored.refer_call_id).to eq("Y1T2nL3")
      expect(restored.event_header).to eq("refer")
    end

    it "handles nil referrer_call_id and expires" do
      sub = RSIP::ReferSubscription.new(
        refer_call_id: "X",
        refer_to: "sip:b@x.com"
      )
      h = sub.to_h
      expect(h["referrer_call_id"]).to be_nil
      expect(h["expires"]).to be_nil
    end
  end
end
