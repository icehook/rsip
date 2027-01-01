require "spec_helper"

# Minimal SIPRequest double — avoids the full parser for transaction tests.
module Helpers
  def minimal_request(method = "OPTIONS")
    double("SIPRequest", method: method)
  end

  def minimal_response(code)
    resp = double("SIPResponse")
    allow(resp).to receive(:status_code).and_return(code)
    resp
  end
end

describe RSIP::Transaction::NonInviteClient do
  include Helpers

  T1 = RSIP::Transaction::Timers::T1
  T2 = RSIP::Transaction::Timers::T2
  T4 = RSIP::Transaction::Timers::T4

  subject(:txn) { described_class.new(minimal_request, transport: :udp) }

  # ─── 1. Initial state ───────────────────────────────────────────────────────

  describe "#state" do
    it "starts in :trying" do
      expect(txn.state).to eq(:trying)
    end
  end

  # ─── 2. initial_timers ──────────────────────────────────────────────────────

  describe "#initial_timers" do
    context "UDP transport" do
      subject(:txn) { described_class.new(minimal_request, transport: :udp) }

      it "returns Timer E (T1) and Timer F (64*T1)" do
        timers = txn.initial_timers
        names = timers.map(&:name)
        expect(names).to include(:timer_e, :timer_f)
      end

      it "sets Timer E interval to T1" do
        timer_e = txn.initial_timers.find { |t| t.name == :timer_e }
        expect(timer_e.interval_ms).to eq(T1)
      end

      it "sets Timer F interval to 64*T1" do
        timer_f = txn.initial_timers.find { |t| t.name == :timer_f }
        expect(timer_f.interval_ms).to eq(64 * T1)
      end
    end

    context "TCP transport" do
      subject(:txn) { described_class.new(minimal_request, transport: :tcp) }

      it "returns only Timer F" do
        timers = txn.initial_timers
        expect(timers.map(&:name)).to eq([:timer_f])
      end

      it "sets Timer F interval to 64*T1" do
        timer_f = txn.initial_timers.first
        expect(timer_f.interval_ms).to eq(64 * T1)
      end
    end
  end

  # ─── 3. 1xx in :trying → :proceeding (UDP resets Timer E to T2) ─────────────

  describe "#receive_response with 1xx in :trying" do
    let(:response) { minimal_response(180) }
    let(:result)   { txn.receive_response(response) }

    it "transitions to :proceeding" do
      expect(result.state).to eq(:proceeding)
    end

    it "passes the response to the TU" do
      pass_action = result.actions.find { |a| a[:type] == :pass_to_tu }
      expect(pass_action).not_to be_nil
      expect(pass_action[:response]).to eq(response)
    end

    context "UDP transport" do
      it "cancels Timer E" do
        cancel_action = result.actions.find { |a| a[:type] == :cancel_timer }
        expect(cancel_action).not_to be_nil
        expect(cancel_action[:name]).to eq(:timer_e)
      end

      it "starts a new Timer E at T2" do
        start_action = result.actions.find { |a| a[:type] == :start_timer }
        expect(start_action).not_to be_nil
        expect(start_action[:timer].name).to eq(:timer_e)
        expect(start_action[:timer].interval_ms).to eq(T2)
      end
    end

    context "TCP transport" do
      subject(:txn) { described_class.new(minimal_request, transport: :tcp) }

      it "does not include timer actions" do
        timer_actions = result.actions.select { |a| [:start_timer, :cancel_timer].include?(a[:type]) }
        expect(timer_actions).to be_empty
      end
    end
  end

  # ─── 4. 1xx in :proceeding → stays :proceeding ──────────────────────────────

  describe "#receive_response with 1xx in :proceeding" do
    before { txn.receive_response(minimal_response(100)) }

    it "stays in :proceeding" do
      result = txn.receive_response(minimal_response(183))
      expect(result.state).to eq(:proceeding)
    end

    it "passes the response to the TU" do
      result = txn.receive_response(minimal_response(183))
      pass_action = result.actions.find { |a| a[:type] == :pass_to_tu }
      expect(pass_action).not_to be_nil
    end
  end

  # ─── 5. 2xx in :trying → :completed, starts Timer K, passes to TU ──────────

  describe "#receive_response with 2xx in :trying" do
    let(:response) { minimal_response(200) }
    let(:result)   { txn.receive_response(response) }

    it "transitions to :completed" do
      expect(result.state).to eq(:completed)
    end

    it "passes the response to the TU" do
      pass_action = result.actions.find { |a| a[:type] == :pass_to_tu }
      expect(pass_action).not_to be_nil
      expect(pass_action[:response]).to eq(response)
    end

    it "starts Timer K" do
      start_action = result.actions.find { |a| a[:type] == :start_timer }
      expect(start_action).not_to be_nil
      expect(start_action[:timer].name).to eq(:timer_k)
    end

    context "UDP transport" do
      it "cancels both active timers before starting Timer K" do
        expect(result.actions).to include({ type: :cancel_timer, name: :timer_e },
                                          { type: :cancel_timer, name: :timer_f })
      end

      it "starts Timer K at T4 (5000 ms)" do
        start_action = result.actions.find { |a| a[:type] == :start_timer }
        expect(start_action[:timer].interval_ms).to eq(T4)
      end
    end

    context "TCP transport" do
      subject(:txn) { described_class.new(minimal_request, transport: :tcp) }

      it "cancels Timer F without cancelling an unscheduled Timer E" do
        expect(result.actions.select { |a| a[:type] == :cancel_timer })
          .to eq([{ type: :cancel_timer, name: :timer_f }])
      end

      it "starts Timer K at 0 ms" do
        start_action = result.actions.find { |a| a[:type] == :start_timer }
        expect(start_action[:timer].interval_ms).to eq(0)
      end
    end
  end

  # ─── 6. 3xx–6xx in :trying → :completed ────────────────────────────────────

  describe "#receive_response with final non-2xx responses" do
    [301, 400, 486, 500, 603].each do |code|
      it "#{code} moves to :completed" do
        result = txn.receive_response(minimal_response(code))
        expect(result.state).to eq(:completed)
      end
    end
  end

  # ─── 7. Timer E fires in :trying → retransmit, double interval, restart E ──

  describe "#timer_fired(:timer_e) in :trying" do
    let(:result) { txn.timer_fired(:timer_e) }

    it "stays in :trying" do
      expect(result.state).to eq(:trying)
    end

    it "includes a retransmit_request action" do
      expect(result.actions).to include(hash_including(type: :retransmit_request))
    end

    it "restarts Timer E" do
      start_action = result.actions.find { |a| a[:type] == :start_timer }
      expect(start_action).not_to be_nil
      expect(start_action[:timer].name).to eq(:timer_e)
    end

    it "doubles the Timer E interval on the first fire (500 → 1000)" do
      start_action = result.actions.find { |a| a[:type] == :start_timer }
      expect(start_action[:timer].interval_ms).to eq(1000)
    end
  end

  # ─── 8. Timer E interval caps at T2 ─────────────────────────────────────────

  describe "Timer E interval cap at T2" do
    it "never exceeds T2 regardless of how many times it fires" do
      # Fire enough times to exceed T2 doubling: 500→1000→2000→4000→4000…
      4.times { txn.timer_fired(:timer_e) }
      result = txn.timer_fired(:timer_e)
      start_action = result.actions.find { |a| a[:type] == :start_timer }
      expect(start_action[:timer].interval_ms).to be <= T2
    end
  end

  # ─── 9. Timer E fires in :proceeding → retransmit at T2, restart at T2 ─────

  describe "#timer_fired(:timer_e) in :proceeding" do
    before { txn.receive_response(minimal_response(100)) }

    let(:result) { txn.timer_fired(:timer_e) }

    it "stays in :proceeding" do
      expect(result.state).to eq(:proceeding)
    end

    it "includes a retransmit_request action" do
      expect(result.actions).to include(hash_including(type: :retransmit_request))
    end

    it "restarts Timer E at exactly T2" do
      start_action = result.actions.find { |a| a[:type] == :start_timer }
      expect(start_action[:timer].interval_ms).to eq(T2)
    end
  end

  # ─── 10. Timer F fires → :terminated, report_timeout ────────────────────────

  describe "#timer_fired(:timer_f)" do
    [:trying, :proceeding].each do |initial_state|
      context "in :#{initial_state}" do
        before do
          txn.receive_response(minimal_response(100)) if initial_state == :proceeding
        end

        it "moves to :terminated" do
          result = txn.timer_fired(:timer_f)
          expect(result.state).to eq(:terminated)
        end

        it "includes a report_timeout action" do
          result = txn.timer_fired(:timer_f)
          expect(result.actions).to include(hash_including(type: :report_timeout))
        end
      end
    end
  end

  it "ignores late E and F events after a final response without ending Timer K's wait" do
    txn.receive_response(minimal_response(180))
    txn.receive_response(minimal_response(486))

    %i[timer_e timer_f].each do |timer|
      result = txn.timer_fired(timer)
      expect(result.state).to eq(:completed)
      expect(result.actions).to be_empty
    end
    expect(txn.timer_fired(:timer_k).state).to eq(:terminated)
  end

  # ─── 11. Timer K fires in :completed → :terminated ──────────────────────────

  describe "#timer_fired(:timer_k) in :completed" do
    before { txn.receive_response(minimal_response(200)) }

    it "moves to :terminated" do
      result = txn.timer_fired(:timer_k)
      expect(result.state).to eq(:terminated)
    end
  end

  # ─── 12. transport_error → :terminated ──────────────────────────────────────

  describe "#transport_error" do
    it "moves to :terminated" do
      result = txn.transport_error
      expect(result.state).to eq(:terminated)
    end

    it "includes a report_transport_error action" do
      result = txn.transport_error
      expect(result.actions).to include(hash_including(type: :report_transport_error))
    end
  end

  # ─── 13. Response in :terminated is ignored ──────────────────────────────────

  describe "#receive_response in :terminated" do
    before { txn.transport_error }

    it "stays in :terminated" do
      result = txn.receive_response(minimal_response(200))
      expect(result.state).to eq(:terminated)
    end

    it "returns no actions" do
      result = txn.receive_response(minimal_response(200))
      expect(result.actions).to be_empty
    end
  end

  # ---------------------------------------------------------------------------
  # to_h
  # ---------------------------------------------------------------------------

  describe "#to_h" do
    subject(:txn) { described_class.new(minimal_request) }

    it "returns a Hash" do
      expect(txn.to_h).to be_a(Hash)
    end

    it "includes version" do
      expect(txn.to_h["version"]).to eq(1)
    end

    it "includes state as string" do
      expect(txn.to_h["state"]).to eq("trying")
    end

    it "includes transport as string" do
      expect(txn.to_h["transport"]).to eq("udp")
    end
  end
end
