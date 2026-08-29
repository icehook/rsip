# frozen_string_literal: true

require "spec_helper"

describe RSIP::Transaction::InviteClient do
  # ---------------------------------------------------------------------------
  # Helpers
  # ---------------------------------------------------------------------------

  # Build a minimal SIPResponse stub with the given status code.
  def stub_response(code)
    instance_double(RSIP::Message::SIPResponse, status_code: code)
  end

  # Build a minimal SIPRequest stub (stands in for the INVITE).
  def stub_request
    instance_double(RSIP::Message::SIPRequest, method: "INVITE")
  end

  let(:request)  { stub_request }
  let(:udp_tc)   { described_class.new(request, transport: :udp) }
  let(:tcp_tc)   { described_class.new(request, transport: :tcp) }

  # ---------------------------------------------------------------------------
  # 1. Initial state
  # ---------------------------------------------------------------------------
  describe "initial state" do
    it "starts in :calling" do
      expect(udp_tc.state).to eq(:calling)
    end
  end

  # ---------------------------------------------------------------------------
  # 2. initial_timers
  # ---------------------------------------------------------------------------
  describe "#initial_timers" do
    context "UDP transport" do
      it "returns Timer A and Timer B" do
        timers = udp_tc.initial_timers
        names  = timers.map(&:name)
        expect(names).to contain_exactly(:timer_a, :timer_b)
      end

      it "Timer A interval is T1 (500 ms)" do
        timer_a = udp_tc.initial_timers.find { |t| t.name == :timer_a }
        expect(timer_a.interval_ms).to eq(RSIP::Transaction::Timers::T1)
      end

      it "Timer B interval is 64 * T1 (32 000 ms)" do
        timer_b = udp_tc.initial_timers.find { |t| t.name == :timer_b }
        expect(timer_b.interval_ms).to eq(RSIP::Transaction::Timers::TIMER_B)
      end
    end

    context "TCP transport" do
      it "returns only Timer B" do
        timers = tcp_tc.initial_timers
        expect(timers.map(&:name)).to eq([:timer_b])
      end

      it "Timer B interval is 64 * T1" do
        timer_b = tcp_tc.initial_timers.first
        expect(timer_b.interval_ms).to eq(RSIP::Transaction::Timers::TIMER_B)
      end
    end
  end

  # ---------------------------------------------------------------------------
  # 3. 1xx in :calling → :proceeding
  # ---------------------------------------------------------------------------
  describe "#receive_response with 1xx in :calling state" do
    let(:response_100) { stub_response(100) }
    let(:response_180) { stub_response(180) }

    it "transitions to :proceeding" do
      result = udp_tc.receive_response(response_180)
      expect(result.state).to eq(:proceeding)
    end

    it "cancels Timer A" do
      result = udp_tc.receive_response(response_100)
      cancel = result.actions.find { |a| a[:type] == :cancel_timer }
      expect(cancel).not_to be_nil
      expect(cancel[:name]).to eq(:timer_a)
    end

    it "passes the response to the TU" do
      result = udp_tc.receive_response(response_180)
      pass = result.actions.find { |a| a[:type] == :pass_to_tu }
      expect(pass).not_to be_nil
      expect(pass[:response]).to eq(response_180)
    end
  end

  # ---------------------------------------------------------------------------
  # 4. 1xx in :proceeding → stays :proceeding
  # ---------------------------------------------------------------------------
  describe "#receive_response with 1xx in :proceeding state" do
    let(:response_180) { stub_response(180) }
    let(:response_183) { stub_response(183) }

    before { udp_tc.receive_response(response_180) }  # enter :proceeding

    it "stays in :proceeding" do
      result = udp_tc.receive_response(response_183)
      expect(result.state).to eq(:proceeding)
    end

    it "does NOT cancel Timer A again" do
      result = udp_tc.receive_response(response_183)
      cancel_actions = result.actions.select { |a| a[:type] == :cancel_timer }
      expect(cancel_actions).to be_empty
    end

    it "still passes the response to the TU" do
      result = udp_tc.receive_response(response_183)
      pass = result.actions.find { |a| a[:type] == :pass_to_tu }
      expect(pass[:response]).to eq(response_183)
    end
  end

  # ---------------------------------------------------------------------------
  # 5. 2xx in :calling → :accepted (RFC 6026)
  # ---------------------------------------------------------------------------
  describe "#receive_response with 2xx in :calling state" do
    let(:response_200) { stub_response(200) }

    it "transitions to :accepted (RFC 6026 Section 8.4, not :terminated)" do
      result = udp_tc.receive_response(response_200)
      expect(result.state).to eq(:accepted)
    end

    it "passes the response to the TU" do
      result = udp_tc.receive_response(response_200)
      pass = result.actions.find { |a| a[:type] == :pass_to_tu }
      expect(pass[:response]).to eq(response_200)
    end

    it "does NOT send ACK (TU handles it per RFC 6026)" do
      result = udp_tc.receive_response(response_200)
      expect(result.actions.map { |a| a[:type] }).not_to include(:send_ack)
    end

    it "starts Timer M (RFC 6026 Section 8.4)" do
      result = udp_tc.receive_response(response_200)
      start_timer = result.actions.find { |a| a[:type] == :start_timer }
      expect(start_timer).not_to be_nil
      expect(start_timer[:timer].name).to eq(:timer_m)
    end

    it "cancels Timer A (no more retransmits needed)" do
      result = udp_tc.receive_response(response_200)
      cancel = result.actions.find { |a| a[:type] == :cancel_timer && a[:name] == :timer_a }
      expect(cancel).not_to be_nil
    end

    it "cancels Timer B" do
      result = udp_tc.receive_response(response_200)
      cancel = result.actions.find { |a| a[:type] == :cancel_timer && a[:name] == :timer_b }
      expect(cancel).not_to be_nil
    end
  end

  # ---------------------------------------------------------------------------
  # 6. 2xx in :proceeding → :accepted (RFC 6026)
  # ---------------------------------------------------------------------------
  describe "#receive_response with 2xx in :proceeding state" do
    let(:response_180) { stub_response(180) }
    let(:response_200) { stub_response(200) }

    before { udp_tc.receive_response(response_180) }

    it "transitions to :accepted (RFC 6026 Section 8.4)" do
      result = udp_tc.receive_response(response_200)
      expect(result.state).to eq(:accepted)
    end

    it "passes the response to the TU" do
      result = udp_tc.receive_response(response_200)
      pass = result.actions.find { |a| a[:type] == :pass_to_tu }
      expect(pass[:response]).to eq(response_200)
    end

    it "starts Timer M" do
      result = udp_tc.receive_response(response_200)
      start_timer = result.actions.find { |a| a[:type] == :start_timer }
      expect(start_timer[:timer].name).to eq(:timer_m)
    end
  end

  # ---------------------------------------------------------------------------
  # RFC 6026 — :accepted state behavior
  # ---------------------------------------------------------------------------
  describe "RFC 6026 :accepted state" do
    let(:response_200) { stub_response(200) }
    let(:response_200b) { stub_response(200) }

    before { udp_tc.receive_response(response_200) }

    it "passes retransmitted 2xx to TU while in :accepted" do
      result = udp_tc.receive_response(response_200b)
      expect(result.state).to eq(:accepted)
      pass = result.actions.find { |a| a[:type] == :pass_to_tu }
      expect(pass).not_to be_nil
    end

    it "ignores non-2xx responses in :accepted" do
      result = udp_tc.receive_response(stub_response(486))
      expect(result.state).to eq(:accepted)
      expect(result.actions).to be_empty
    end

    it "transitions :accepted -> :terminated when Timer M fires" do
      result = udp_tc.timer_fired(:timer_m)
      expect(result.state).to eq(:terminated)
    end

    it "ignores Timer M in states other than :accepted" do
      tc = RSIP::Transaction::InviteClient.new(stub_request, transport: :udp)
      result = tc.timer_fired(:timer_m)
      expect(result.state).to eq(:calling)
    end
  end

  # ---------------------------------------------------------------------------
  # 7. 3xx in :calling → :completed
  # ---------------------------------------------------------------------------
  describe "#receive_response with 3xx in :calling state" do
    let(:response_301) { stub_response(301) }

    it "transitions to :completed" do
      result = udp_tc.receive_response(response_301)
      expect(result.state).to eq(:completed)
    end

    it "includes a send_ack action" do
      result = udp_tc.receive_response(response_301)
      expect(result.actions.map { |a| a[:type] }).to include(:send_ack)
    end

    it "starts Timer D" do
      result = udp_tc.receive_response(response_301)
      start = result.actions.find { |a| a[:type] == :start_timer }
      expect(start).not_to be_nil
      expect(start[:timer].name).to eq(:timer_d)
    end

    it "Timer D is 32 000 ms for UDP" do
      result = udp_tc.receive_response(response_301)
      timer_d = result.actions.find { |a| a[:type] == :start_timer }[:timer]
      expect(timer_d.interval_ms).to eq(32_000)
    end

    it "Timer D is 0 ms for TCP" do
      result = tcp_tc.receive_response(response_301)
      timer_d = result.actions.find { |a| a[:type] == :start_timer }[:timer]
      expect(timer_d.interval_ms).to eq(0)
    end
  end

  # ---------------------------------------------------------------------------
  # 8. 4xx / 5xx / 6xx in :calling → :completed
  # ---------------------------------------------------------------------------
  describe "#receive_response with 4xx, 5xx, 6xx in :calling state" do
    [404, 500, 600].each do |code|
      context "#{code} response" do
        let(:response) { stub_response(code) }

        it "transitions to :completed" do
          expect(udp_tc.receive_response(response).state).to eq(:completed)
        end

        it "sends ACK" do
          result = udp_tc.receive_response(response)
          expect(result.actions.map { |a| a[:type] }).to include(:send_ack)
        end

        it "starts Timer D" do
          result = udp_tc.receive_response(response)
          start = result.actions.find { |a| a[:type] == :start_timer }
          expect(start[:timer].name).to eq(:timer_d)
        end
      end
    end
  end

  # ---------------------------------------------------------------------------
  # 9. Timer A fires → retransmit + restart with doubled interval
  # ---------------------------------------------------------------------------
  describe "#timer_fired(:timer_a) in :calling" do
    it "retransmits the INVITE" do
      result = udp_tc.timer_fired(:timer_a)
      expect(result.actions.map { |a| a[:type] }).to include(:retransmit_request)
    end

    it "restarts Timer A" do
      result = udp_tc.timer_fired(:timer_a)
      start = result.actions.find { |a| a[:type] == :start_timer }
      expect(start[:timer].name).to eq(:timer_a)
    end

    it "Timer A interval after first fire is 2 * T1" do
      result = udp_tc.timer_fired(:timer_a)
      start  = result.actions.find { |a| a[:type] == :start_timer }
      expect(start[:timer].interval_ms).to eq(2 * RSIP::Transaction::Timers::T1)
    end
  end

  # ---------------------------------------------------------------------------
  # 10. Timer A fires twice → doubling
  # ---------------------------------------------------------------------------
  describe "#timer_fired(:timer_a) doubling behaviour" do
    it "interval is 2*T1 after first fire, 4*T1 after second" do
      result1 = udp_tc.timer_fired(:timer_a)
      interval1 = result1.actions.find { |a| a[:type] == :start_timer }[:timer].interval_ms
      expect(interval1).to eq(2 * RSIP::Transaction::Timers::T1)

      result2 = udp_tc.timer_fired(:timer_a)
      interval2 = result2.actions.find { |a| a[:type] == :start_timer }[:timer].interval_ms
      expect(interval2).to eq(4 * RSIP::Transaction::Timers::T1)
    end
  end

  # ---------------------------------------------------------------------------
  # 11. Timer A interval caps at T2
  # ---------------------------------------------------------------------------
  describe "#timer_fired(:timer_a) cap at T2" do
    it "caps the interval at T2 (4 000 ms)" do
      # Fire enough times to exceed T2
      # T1=500 → 1000 → 2000 → 4000 → cap at 4000
      # After 3 fires the new interval hits T2
      fire_count = 10
      last_interval = nil
      fire_count.times do
        result = udp_tc.timer_fired(:timer_a)
        start = result.actions.find { |a| a[:type] == :start_timer }
        last_interval = start[:timer].interval_ms if start
      end
      expect(last_interval).to eq(RSIP::Transaction::Timers::T2)
    end
  end

  # ---------------------------------------------------------------------------
  # 12. Timer B fires in :calling → :terminated, report timeout
  # ---------------------------------------------------------------------------
  describe "#timer_fired(:timer_b) in :calling" do
    it "transitions to :terminated" do
      result = udp_tc.timer_fired(:timer_b)
      expect(result.state).to eq(:terminated)
    end

    it "includes report_timeout action" do
      result = udp_tc.timer_fired(:timer_b)
      expect(result.actions.map { |a| a[:type] }).to include(:report_timeout)
    end
  end

  describe "#timer_fired(:timer_b) in :proceeding" do
    before { udp_tc.receive_response(stub_response(180)) }

    it "transitions to :terminated" do
      result = udp_tc.timer_fired(:timer_b)
      expect(result.state).to eq(:terminated)
    end

    it "includes report_timeout action" do
      result = udp_tc.timer_fired(:timer_b)
      expect(result.actions.map { |a| a[:type] }).to include(:report_timeout)
    end
  end

  # ---------------------------------------------------------------------------
  # 13. Timer D fires in :completed → :terminated
  # ---------------------------------------------------------------------------
  describe "#timer_fired(:timer_d) in :completed" do
    before { udp_tc.receive_response(stub_response(404)) }

    it "transitions to :terminated" do
      result = udp_tc.timer_fired(:timer_d)
      expect(result.state).to eq(:terminated)
    end

    it "returns no additional actions" do
      result = udp_tc.timer_fired(:timer_d)
      expect(result.actions).to be_empty
    end
  end

  # ---------------------------------------------------------------------------
  # 14. transport_error → :terminated
  # ---------------------------------------------------------------------------
  describe "#transport_error" do
    it "transitions to :terminated" do
      result = udp_tc.transport_error
      expect(result.state).to eq(:terminated)
    end

    it "includes report_transport_error action" do
      result = udp_tc.transport_error
      expect(result.actions.map { |a| a[:type] }).to include(:report_transport_error)
    end
  end

  # ---------------------------------------------------------------------------
  # 15. Responses in :terminated are ignored
  # ---------------------------------------------------------------------------
  describe "#receive_response in :terminated state" do
    before { udp_tc.transport_error }  # force :terminated

    [100, 180, 200, 404, 500].each do |code|
      it "ignores a #{code} response (returns state=:terminated, actions=[])" do
        result = udp_tc.receive_response(stub_response(code))
        expect(result.state).to eq(:terminated)
        expect(result.actions).to be_empty
      end
    end
  end

  # ---------------------------------------------------------------------------
  # Bonus: retransmitted final response in :completed absorbs + resends ACK
  # ---------------------------------------------------------------------------
  describe "#receive_response with final response in :completed" do
    let(:response_404) { stub_response(404) }

    before { udp_tc.receive_response(stub_response(486)) }  # enter :completed

    it "stays in :completed" do
      result = udp_tc.receive_response(response_404)
      expect(result.state).to eq(:completed)
    end

    it "resends ACK" do
      result = udp_tc.receive_response(response_404)
      expect(result.actions.map { |a| a[:type] }).to include(:send_ack)
    end
  end

  # ---------------------------------------------------------------------------
  # to_h
  # ---------------------------------------------------------------------------

  describe "#to_h" do
    subject(:txn) { described_class.new(stub_request) }

    it "returns a Hash" do
      expect(txn.to_h).to be_a(Hash)
    end

    it "includes version" do
      expect(txn.to_h["version"]).to eq(1)
    end

    it "includes state as string" do
      expect(txn.to_h["state"]).to eq("calling")
    end

    it "includes transport as string" do
      expect(txn.to_h["transport"]).to eq("udp")
    end

    it "reflects state changes" do
      resp = stub_response(200)
      txn.receive_response(resp)
      expect(txn.to_h["state"]).to eq("accepted")
    end
  end
end
