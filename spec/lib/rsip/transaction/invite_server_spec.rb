require "spec_helper"

describe RSIP::Transaction::InviteServer do
  T = RSIP::Transaction::Timers

  # ---------------------------------------------------------------------------
  # Helpers to build minimal SIP messages without a full parse.
  # ---------------------------------------------------------------------------

  # @param method [String] SIP method name, e.g. "INVITE" or "ACK"
  # @return [RSIP::Message::SIPRequest]
  def make_request(method)
    RSIP::Message::SIPRequest.new(nil, { "method" => method }, [])
  end

  # @param code [Integer] SIP status code
  # @return [RSIP::Message::SIPResponse]
  def make_response(code)
    RSIP::Message::SIPResponse.new(
      nil,
      { "status" => code, "version" => "2.0", "reason" => "Reason" },
      []
    )
  end

  let(:invite) { make_request("INVITE") }
  let(:ack)    { make_request("ACK") }

  # ---------------------------------------------------------------------------
  # 1. Construction
  # ---------------------------------------------------------------------------

  describe ".new" do
    it "starts in :proceeding state" do
      txn = described_class.new(invite)
      expect(txn.state).to eq(:proceeding)
    end

    it "emits { type: :send_provisional, code: 100 } in construction_result (RFC 3261 s.17.2.1)" do
      txn = described_class.new(invite)
      result = txn.construction_result
      expect(result.state).to eq(:proceeding)
      expect(result.actions).to include(type: :send_provisional, code: 100)
    end

    it "construction_result contains exactly the auto-100 action" do
      txn = described_class.new(invite)
      expect(txn.construction_result.actions.length).to eq(1)
    end

    it "initial_timers returns an empty array" do
      txn = described_class.new(invite)
      expect(txn.initial_timers).to eq([])
    end
  end

  # ---------------------------------------------------------------------------
  # 2. send_response(1xx) in :proceeding
  # ---------------------------------------------------------------------------

  describe "#send_response with 1xx in :proceeding" do
    it "stays in :proceeding" do
      txn = described_class.new(invite)
      result = txn.send_response(make_response(180))
      expect(result.state).to eq(:proceeding)
    end

    it "returns a :send_response action carrying the response" do
      txn = described_class.new(invite)
      resp = make_response(183)
      result = txn.send_response(resp)
      expect(result.actions).to include(type: :send_response, response: resp)
    end

    it "does not start any timers" do
      txn = described_class.new(invite)
      result = txn.send_response(make_response(180))
      start_actions = result.actions.select { |a| a[:type] == :start_timer }
      expect(start_actions).to be_empty
    end
  end

  # ---------------------------------------------------------------------------
  # 3. send_response(2xx) in :proceeding
  # ---------------------------------------------------------------------------

  describe "#send_response with 2xx in :proceeding" do
    it "moves to :terminated (TU retransmits 2xx per RFC 3261 s.13.3.1.4)" do
      txn = described_class.new(invite)
      result = txn.send_response(make_response(200))
      expect(result.state).to eq(:terminated)
    end

    it "returns a :send_response action" do
      txn = described_class.new(invite)
      resp = make_response(200)
      result = txn.send_response(resp)
      expect(result.actions).to include(type: :send_response, response: resp)
    end

    it "updates the state accessor" do
      txn = described_class.new(invite)
      txn.send_response(make_response(200))
      expect(txn.state).to eq(:terminated)
    end
  end

  # ---------------------------------------------------------------------------
  # 4 & 5. send_response(3xx–6xx) in :proceeding → :completed
  # ---------------------------------------------------------------------------

  describe "#send_response with 3xx–6xx in :proceeding" do
    [302, 400, 486, 500, 600].each do |code|
      context "with #{code}" do
        let(:txn)    { described_class.new(invite) }
        let(:resp)   { make_response(code) }
        let(:result) { txn.send_response(resp) }

        it "moves to :completed" do
          expect(result.state).to eq(:completed)
        end

        it "returns a :send_response action" do
          expect(result.actions).to include(type: :send_response, response: resp)
        end

        it "starts Timer H (RFC 3261 s.17.2.1)" do
          h_action = result.actions.find { |a| a[:type] == :start_timer && a[:timer]&.name == :timer_h }
          expect(h_action).not_to be_nil
          expect(h_action[:timer].interval_ms).to eq(T::TIMER_H)
        end
      end
    end

    context "UDP transport" do
      let(:txn)    { described_class.new(invite, transport: :udp) }
      let(:result) { txn.send_response(make_response(486)) }

      it "starts Timer G (RFC 3261 s.17.2.1)" do
        g_action = result.actions.find { |a| a[:type] == :start_timer && a[:timer]&.name == :timer_g }
        expect(g_action).not_to be_nil
        expect(g_action[:timer].interval_ms).to eq(T::TIMER_G)
      end
    end
  end

  # ---------------------------------------------------------------------------
  # 6. INVITE retransmit in :proceeding
  # ---------------------------------------------------------------------------

  describe "#receive_request — INVITE retransmit in :proceeding" do
    it "stays in :proceeding and returns :resend_last_provisional (RFC 3261 s.17.2.1)" do
      txn = described_class.new(invite)
      result = txn.receive_request(invite)
      expect(result.state).to eq(:proceeding)
      expect(result.actions).to include(type: :resend_last_provisional)
    end
  end

  # ---------------------------------------------------------------------------
  # 7. INVITE retransmit in :completed
  # ---------------------------------------------------------------------------

  describe "#receive_request — INVITE retransmit in :completed" do
    it "stays in :completed and returns :resend_last_final (RFC 3261 s.17.2.1)" do
      txn = described_class.new(invite)
      txn.send_response(make_response(486))
      result = txn.receive_request(invite)
      expect(result.state).to eq(:completed)
      expect(result.actions).to include(type: :resend_last_final)
    end
  end

  # ---------------------------------------------------------------------------
  # 8. ACK received in :completed
  # ---------------------------------------------------------------------------

  describe "#receive_request — ACK in :completed (RFC 3261 s.17.2.1)" do
    let(:txn) { described_class.new(invite, transport: :udp) }

    before { txn.send_response(make_response(486)) }

    let(:result) { txn.receive_request(ack) }

    it "moves to :confirmed" do
      expect(result.state).to eq(:confirmed)
    end

    it "cancels Timer G" do
      expect(result.actions).to include(type: :cancel_timer, name: :timer_g)
    end

    it "cancels Timer H" do
      expect(result.actions).to include(type: :cancel_timer, name: :timer_h)
    end

    it "starts Timer I with T4 interval for UDP" do
      i_action = result.actions.find { |a| a[:type] == :start_timer && a[:timer]&.name == :timer_i }
      expect(i_action).not_to be_nil
      expect(i_action[:timer].interval_ms).to eq(T::TIMER_I)
    end
  end

  # ---------------------------------------------------------------------------
  # 8 (cont). ACK retransmit in :confirmed — ignore
  # ---------------------------------------------------------------------------

  describe "#receive_request — ACK retransmit in :confirmed" do
    it "stays in :confirmed with no actions" do
      txn = described_class.new(invite)
      txn.send_response(make_response(486))
      txn.receive_request(ack)
      result = txn.receive_request(ack)
      expect(result.state).to eq(:confirmed)
      expect(result.actions).to be_empty
    end
  end

  # ---------------------------------------------------------------------------
  # 9. Timer G fires in :completed
  # ---------------------------------------------------------------------------

  describe "#timer_fired(:timer_g) in :completed" do
    let(:txn) { described_class.new(invite, transport: :udp) }

    before { txn.send_response(make_response(486)) }

    it "stays in :completed" do
      result = txn.timer_fired(:timer_g)
      expect(result.state).to eq(:completed)
    end

    it "returns :resend_last_final action" do
      result = txn.timer_fired(:timer_g)
      expect(result.actions).to include(type: :resend_last_final)
    end

    it "restarts Timer G" do
      result = txn.timer_fired(:timer_g)
      start_action = result.actions.find { |a| a[:type] == :start_timer && a[:timer]&.name == :timer_g }
      expect(start_action).not_to be_nil
    end

    it "doubles the Timer G interval on first fire" do
      result = txn.timer_fired(:timer_g)
      new_timer = result.actions.find { |a|
        a[:type] == :start_timer && a[:timer]&.name == :timer_g
      }[:timer]
      expect(new_timer.interval_ms).to eq(T::TIMER_G * 2)
    end
  end

  # ---------------------------------------------------------------------------
  # 10. Timer G doubling caps at T2
  # ---------------------------------------------------------------------------

  describe "#timer_fired(:timer_g) — interval doubles and caps at T2" do
    it "never exceeds T2 after many fires" do
      txn = described_class.new(invite, transport: :udp)
      txn.send_response(make_response(486))

      last_interval = nil
      12.times do
        result = txn.timer_fired(:timer_g)
        action = result.actions.find { |a|
          a[:type] == :start_timer && a[:timer]&.name == :timer_g
        }
        last_interval = action[:timer].interval_ms
      end

      expect(last_interval).to eq(T::T2)
    end

    it "doubles correctly through the sequence T1→2T1→4T1→...→T2" do
      txn = described_class.new(invite, transport: :udp)
      txn.send_response(make_response(486))

      # Expected: 1000, 2000, 4000 (= T2), 4000, 4000, ...
      intervals = Array.new(4) do
        result = txn.timer_fired(:timer_g)
        result.actions.find { |a|
          a[:type] == :start_timer && a[:timer]&.name == :timer_g
        }[:timer].interval_ms
      end

      # T1=500: doubled 1→1000, 1000→2000, 2000→4000 (T2), 4000→4000 (capped)
      expect(intervals[0]).to eq([T::TIMER_G * 2,       T::T2].min)
      expect(intervals[1]).to eq([T::TIMER_G * 4,       T::T2].min)
      expect(intervals[2]).to eq([T::TIMER_G * 8,       T::T2].min)
      expect(intervals[3]).to eq(T::T2)
    end
  end

  # ---------------------------------------------------------------------------
  # 11. Timer H fires in :completed
  # ---------------------------------------------------------------------------

  describe "#timer_fired(:timer_h) in :completed" do
    it "moves to :terminated and reports timeout (RFC 3261 s.17.2.1)" do
      txn = described_class.new(invite)
      txn.send_response(make_response(486))
      result = txn.timer_fired(:timer_h)
      expect(result.state).to eq(:terminated)
      expect(result.actions).to include(type: :report_timeout)
    end
  end

  # ---------------------------------------------------------------------------
  # 12. Timer I fires in :confirmed
  # ---------------------------------------------------------------------------

  describe "#timer_fired(:timer_i) in :confirmed" do
    it "moves to :terminated (RFC 3261 s.17.2.1)" do
      txn = described_class.new(invite)
      txn.send_response(make_response(486))
      txn.receive_request(ack)
      result = txn.timer_fired(:timer_i)
      expect(result.state).to eq(:terminated)
    end
  end

  # ---------------------------------------------------------------------------
  # 13. transport_error
  # ---------------------------------------------------------------------------

  describe "#transport_error" do
    it "moves to :terminated from :proceeding and returns :report_transport_error" do
      txn = described_class.new(invite)
      result = txn.transport_error
      expect(result.state).to eq(:terminated)
      expect(result.actions).to include(type: :report_transport_error)
    end

    it "moves to :terminated from :completed" do
      txn = described_class.new(invite)
      txn.send_response(make_response(486))
      result = txn.transport_error
      expect(result.state).to eq(:terminated)
      expect(result.actions).to include(type: :report_transport_error)
    end

    it "moves to :terminated from :confirmed" do
      txn = described_class.new(invite)
      txn.send_response(make_response(486))
      txn.receive_request(ack)
      result = txn.transport_error
      expect(result.state).to eq(:terminated)
      expect(result.actions).to include(type: :report_transport_error)
    end
  end

  # ---------------------------------------------------------------------------
  # 14. TCP transport — no Timer G
  # ---------------------------------------------------------------------------

  describe "TCP transport" do
    let(:txn) { described_class.new(invite, transport: :tcp) }

    it "does NOT start Timer G on entering :completed (RFC 3261 s.17.2.1)" do
      result = txn.send_response(make_response(486))
      g_action = result.actions.find { |a| a[:type] == :start_timer && a[:timer]&.name == :timer_g }
      expect(g_action).to be_nil
    end

    it "still starts Timer H on entering :completed" do
      result = txn.send_response(make_response(486))
      h_action = result.actions.find { |a| a[:type] == :start_timer && a[:timer]&.name == :timer_h }
      expect(h_action).not_to be_nil
    end

    it "starts Timer I with interval 0 on entering :confirmed (RFC 3261 s.17.2.1)" do
      txn.send_response(make_response(486))
      result = txn.receive_request(ack)
      i_action = result.actions.find { |a| a[:type] == :start_timer && a[:timer]&.name == :timer_i }
      expect(i_action).not_to be_nil
      expect(i_action[:timer].interval_ms).to eq(0)
    end
  end

  # ---------------------------------------------------------------------------
  # send_response in :completed — reject
  # ---------------------------------------------------------------------------

  describe "#send_response in :completed state" do
    it "returns :completed with no actions (already sent final)" do
      txn = described_class.new(invite)
      txn.send_response(make_response(486))
      result = txn.send_response(make_response(200))
      expect(result.state).to eq(:completed)
      expect(result.actions).to be_empty
    end
  end

  # ---------------------------------------------------------------------------
  # Ignore events in :terminated
  # ---------------------------------------------------------------------------

  describe "events ignored in :terminated state" do
    let(:txn) do
      t = described_class.new(invite)
      t.transport_error
      t
    end

    it "receive_request returns :terminated with no actions" do
      result = txn.receive_request(invite)
      expect(result.state).to eq(:terminated)
      expect(result.actions).to be_empty
    end

    it "timer_fired returns :terminated with no actions" do
      result = txn.timer_fired(:timer_h)
      expect(result.state).to eq(:terminated)
      expect(result.actions).to be_empty
    end
  end
end
