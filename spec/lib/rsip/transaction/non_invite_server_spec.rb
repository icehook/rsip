require "spec_helper"

describe RSIP::Transaction::NonInviteServer do
  # ---------------------------------------------------------------------------
  # Helpers
  # ---------------------------------------------------------------------------

  def build_request
    instance_double(
      "RSIP::Message::SIPRequest",
      method: "OPTIONS"
    )
  end

  def build_response(status_code)
    instance_double(
      "RSIP::Message::SIPResponse",
      status_code: status_code
    )
  end

  let(:request)     { build_request }
  let(:tx_udp)      { described_class.new(request, transport: :udp) }
  let(:tx_tcp)      { described_class.new(request, transport: :tcp) }

  # Alias for the default transaction under test (UDP)
  subject(:tx)      { tx_udp }

  # ---------------------------------------------------------------------------
  # 1. Initial state
  # ---------------------------------------------------------------------------

  describe "initial state" do
    it "starts in the :trying state" do
      expect(tx.state).to eq(:trying)
    end

    it "exposes no initial timers" do
      expect(tx.initial_timers).to eq([])
    end
  end

  # ---------------------------------------------------------------------------
  # 2. receive_request in :trying → no actions
  # ---------------------------------------------------------------------------

  describe "#receive_request in :trying" do
    it "returns :trying state with no actions (TU has not responded yet)" do
      result = tx.receive_request(request)

      expect(result.state).to eq(:trying)
      expect(result.actions).to be_empty
    end

    it "does not change state" do
      tx.receive_request(request)
      expect(tx.state).to eq(:trying)
    end
  end

  # ---------------------------------------------------------------------------
  # 3. send_response(1xx) in :trying → :proceeding
  # ---------------------------------------------------------------------------

  describe "#send_response with 1xx in :trying" do
    let(:prov) { build_response(100) }

    it "transitions to :proceeding" do
      tx.send_response(prov)
      expect(tx.state).to eq(:proceeding)
    end

    it "returns :proceeding in the result" do
      result = tx.send_response(prov)
      expect(result.state).to eq(:proceeding)
    end

    it "includes a :send_response action with the response" do
      result = tx.send_response(prov)
      expect(result.actions).to include(
        hash_including(type: :send_response, response: prov)
      )
    end

    it "does not start Timer J" do
      result = tx.send_response(prov)
      timer_actions = result.actions.select { |a| a[:type] == :start_timer }
      expect(timer_actions).to be_empty
    end

    it "stores last_provisional" do
      tx.send_response(prov)
      expect(tx.last_provisional).to eq(prov)
    end
  end

  # ---------------------------------------------------------------------------
  # 4. send_response(1xx) in :proceeding → stays :proceeding
  # ---------------------------------------------------------------------------

  describe "#send_response with 1xx in :proceeding" do
    let(:prov1) { build_response(100) }
    let(:prov2) { build_response(180) }

    before { tx.send_response(prov1) }

    it "remains in :proceeding" do
      tx.send_response(prov2)
      expect(tx.state).to eq(:proceeding)
    end

    it "returns :proceeding in the result" do
      result = tx.send_response(prov2)
      expect(result.state).to eq(:proceeding)
    end

    it "includes a :send_response action" do
      result = tx.send_response(prov2)
      expect(result.actions).to include(
        hash_including(type: :send_response, response: prov2)
      )
    end

    it "updates last_provisional to the latest response" do
      tx.send_response(prov2)
      expect(tx.last_provisional).to eq(prov2)
    end
  end

  # ---------------------------------------------------------------------------
  # 5. receive_request in :proceeding → resend last provisional
  # ---------------------------------------------------------------------------

  describe "#receive_request in :proceeding" do
    let(:prov) { build_response(100) }

    before { tx.send_response(prov) }

    it "returns :proceeding state" do
      result = tx.receive_request(request)
      expect(result.state).to eq(:proceeding)
    end

    it "includes :resend_last_provisional action" do
      result = tx.receive_request(request)
      expect(result.actions).to include(hash_including(type: :resend_last_provisional))
    end

    it "does not change state" do
      tx.receive_request(request)
      expect(tx.state).to eq(:proceeding)
    end
  end

  # ---------------------------------------------------------------------------
  # 6. send_response(2xx) in :trying → :completed, starts Timer J
  # ---------------------------------------------------------------------------

  describe "#send_response with 2xx in :trying" do
    let(:ok) { build_response(200) }

    it "transitions to :completed" do
      tx.send_response(ok)
      expect(tx.state).to eq(:completed)
    end

    it "returns :completed in the result" do
      result = tx.send_response(ok)
      expect(result.state).to eq(:completed)
    end

    it "includes a :send_response action with the response" do
      result = tx.send_response(ok)
      expect(result.actions).to include(
        hash_including(type: :send_response, response: ok)
      )
    end

    it "starts Timer J (UDP: 32 000 ms)" do
      result = tx.send_response(ok)
      start_timer = result.actions.find { |a| a[:type] == :start_timer }
      expect(start_timer).not_to be_nil
      expect(start_timer[:timer].name).to eq(:timer_j)
      expect(start_timer[:timer].interval_ms).to eq(32_000)
    end

    it "stores last_final" do
      tx.send_response(ok)
      expect(tx.last_final).to eq(ok)
    end
  end

  # ---------------------------------------------------------------------------
  # 7. send_response(4xx) → :completed
  # ---------------------------------------------------------------------------

  describe "#send_response with 4xx" do
    let(:not_found) { build_response(404) }

    it "transitions to :completed" do
      tx.send_response(not_found)
      expect(tx.state).to eq(:completed)
    end

    it "stores last_final" do
      tx.send_response(not_found)
      expect(tx.last_final).to eq(not_found)
    end

    it "starts Timer J" do
      result = tx.send_response(not_found)
      start_timer = result.actions.find { |a| a[:type] == :start_timer }
      expect(start_timer).not_to be_nil
      expect(start_timer[:timer].name).to eq(:timer_j)
    end
  end

  # ---------------------------------------------------------------------------
  # 8. receive_request in :completed → resend last final
  # ---------------------------------------------------------------------------

  describe "#receive_request in :completed" do
    let(:ok) { build_response(200) }

    before { tx.send_response(ok) }

    it "returns :completed state" do
      result = tx.receive_request(request)
      expect(result.state).to eq(:completed)
    end

    it "includes :resend_last_final action" do
      result = tx.receive_request(request)
      expect(result.actions).to include(hash_including(type: :resend_last_final))
    end

    it "does not change state" do
      tx.receive_request(request)
      expect(tx.state).to eq(:completed)
    end
  end

  # ---------------------------------------------------------------------------
  # 9. Timer J fires → :terminated
  # ---------------------------------------------------------------------------

  describe "#timer_fired(:timer_j) in :completed" do
    let(:ok) { build_response(200) }

    before { tx.send_response(ok) }

    it "transitions to :terminated" do
      tx.timer_fired(:timer_j)
      expect(tx.state).to eq(:terminated)
    end

    it "returns :terminated in the result" do
      result = tx.timer_fired(:timer_j)
      expect(result.state).to eq(:terminated)
    end

    it "returns no actions" do
      result = tx.timer_fired(:timer_j)
      expect(result.actions).to be_empty
    end
  end

  # ---------------------------------------------------------------------------
  # 10. transport_error → :terminated
  # ---------------------------------------------------------------------------

  describe "#transport_error" do
    it "transitions to :terminated from :trying" do
      tx.transport_error
      expect(tx.state).to eq(:terminated)
    end

    it "returns :terminated in the result" do
      result = tx.transport_error
      expect(result.state).to eq(:terminated)
    end

    it "includes :report_transport_error action" do
      result = tx.transport_error
      expect(result.actions).to include(hash_including(type: :report_transport_error))
    end

    it "transitions to :terminated even when already in :completed" do
      ok = build_response(200)
      tx.send_response(ok)
      tx.transport_error
      expect(tx.state).to eq(:terminated)
    end
  end

  # ---------------------------------------------------------------------------
  # 11. send_response in :completed → rejected (final already sent)
  # ---------------------------------------------------------------------------

  describe "#send_response in :completed" do
    let(:ok)    { build_response(200) }
    let(:extra) { build_response(200) }

    before { tx.send_response(ok) }

    it "returns :completed state without changing it" do
      result = tx.send_response(extra)
      expect(result.state).to eq(:completed)
      expect(tx.state).to eq(:completed)
    end

    it "returns no actions (duplicate final is silently dropped)" do
      result = tx.send_response(extra)
      expect(result.actions).to be_empty
    end

    it "does not overwrite last_final" do
      tx.send_response(extra)
      expect(tx.last_final).to eq(ok)
    end
  end

  # ---------------------------------------------------------------------------
  # 12. TCP: Timer J interval is 0
  # ---------------------------------------------------------------------------

  describe "TCP transport" do
    let(:ok) { build_response(200) }

    it "starts Timer J with interval 0 ms on entering :completed" do
      result = tx_tcp.send_response(ok)
      start_timer = result.actions.find { |a| a[:type] == :start_timer }
      expect(start_timer).not_to be_nil
      expect(start_timer[:timer].name).to eq(:timer_j)
      expect(start_timer[:timer].interval_ms).to eq(0)
    end
  end

  # ---------------------------------------------------------------------------
  # to_h
  # ---------------------------------------------------------------------------

  describe "#to_h" do
    subject(:txn) { described_class.new(build_request) }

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
