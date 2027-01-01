require "spec_helper"
require "rsip/message"

# Ticket #61: FSM timer-edge coverage.
#
# The transaction FSMs are not pure: timer_fired and receive_* mutate @state
# and @reliable_outstanding. Each case therefore drives a FRESH FSM instance
# and asserts both the returned Result actions and the final @state.
#
# RFC 3261 Section 17: transaction state machines. Timer G/H/I per s.17.2.1
# (INVITE server), Timer J per s.17.2.2 (non-INVITE server), Timer A/B/D/M
# per s.17.1.1 (INVITE client), Timer E/F/K per s.17.1.2 (non-INVITE client),
# Timer M per RFC 6026 s.8.4.
RSpec.describe "Transaction FSM timer edges" do
  let(:request) do
    RSIP::Message.parse(
      "REGISTER sip:example.com SIP/2.0\r\n" \
      "Via: SIP/2.0/UDP client.example.com;branch=z9hG4bK-timer\r\n" \
      "From: <sip:alice@example.com>;tag=from-tag\r\n" \
      "To: <sip:alice@example.com>\r\n" \
      "Call-ID: timer-edge@example.com\r\n" \
      "CSeq: 1 REGISTER\r\n" \
      "Max-Forwards: 70\r\n" \
      "Content-Length: 0\r\n\r\n"
    )
  end

  let(:invite) do
    RSIP::Message.parse(
      "INVITE sip:bob@example.com SIP/2.0\r\n" \
      "Via: SIP/2.0/UDP client.example.com;branch=z9hG4bK-timer\r\n" \
      "From: <sip:alice@example.com>;tag=from-tag\r\n" \
      "To: <sip:bob@example.com>\r\n" \
      "Call-ID: timer-edge@example.com\r\n" \
      "CSeq: 1 INVITE\r\n" \
      "Max-Forwards: 70\r\n" \
      "Content-Length: 0\r\n\r\n"
    )
  end

  # Builds one fresh FSM in the requested state using only public API.
  builders = {
    RSIP::Transaction::InviteClient => {
      request: :invite,
      initial: :calling,
      timers: %i[timer_a timer_b timer_d timer_m],
      states: %i[calling proceeding completed accepted terminated],
      transitions: {
        proceeding: ->(fsm) { fsm.receive_response(provisional_response) },
        completed: ->(fsm) { fsm.receive_response(final_error_response) },
        accepted: ->(fsm) { fsm.receive_response(ok_response) },
        terminated: lambda(&:transport_error)
      }
    },
    RSIP::Transaction::InviteServer => {
      request: :invite,
      initial: :proceeding,
      timers: %i[timer_g timer_h timer_i],
      states: %i[proceeding completed confirmed terminated],
      transitions: {
        completed: ->(fsm) { fsm.send_response(final_error_response) },
        confirmed: lambda { |fsm|
          fsm.send_response(final_error_response)
          fsm.receive_request(ack_for_invite)
        },
        terminated: lambda(&:transport_error)
      }
    },
    RSIP::Transaction::NonInviteClient => {
      request: :request,
      initial: :trying,
      timers: %i[timer_e timer_f timer_k],
      states: %i[trying proceeding completed terminated],
      transitions: {
        proceeding: ->(fsm) { fsm.receive_response(provisional_response) },
        completed: ->(fsm) { fsm.receive_response(final_error_response) },
        terminated: lambda(&:transport_error)
      }
    },
    RSIP::Transaction::NonInviteServer => {
      request: :request,
      initial: :trying,
      timers: %i[timer_j],
      states: %i[trying proceeding completed terminated],
      transitions: {
        proceeding: ->(fsm) { fsm.send_response(provisional_response) },
        completed: ->(fsm) { fsm.send_response(final_error_response) },
        terminated: lambda(&:transport_error)
      }
    }
  }

  builders.each do |fsm_class, spec|
    context fsm_class.name.split("::").last do
      spec[:timers].each do |timer|
        spec[:states].each do |state|
          it "timer_fired(:#{timer}) in :#{state} keeps invariants" do
            fsm = build_fsm(fsm_class, spec, state)
            before_state = fsm.state

            result = fsm.timer_fired(timer)

            expect(result).to respond_to(:actions)
            expect(result.state).to eq(fsm.state)
            verify_timer_semantics(timer, before_state, fsm, result)
          end
        end
      end

      it "duplicate timer fires in the same state stay consistent" do
        timer = spec[:timers].first
        state = spec[:initial]

        fsm = build_fsm(fsm_class, spec, state)
        first = fsm.timer_fired(timer)
        second = fsm.timer_fired(timer)

        expect(second.state).to eq(fsm.state)
        expect(second.actions).to eq(first.actions) unless second.state != first.state
      end
    end
  end

  # Helpers referenced from the lazy builder lambdas.

  def provisional_response
    @provisional_response ||= RSIP::Message.parse(
      "SIP/2.0 100 Trying\r\n" \
      "Via: SIP/2.0/UDP client.example.com;branch=z9hG4bK-timer\r\n" \
      "From: <sip:alice@example.com>;tag=from-tag\r\n" \
      "To: <sip:alice@example.com>\r\n" \
      "Call-ID: timer-edge@example.com\r\n" \
      "CSeq: 1 REGISTER\r\n" \
      "Content-Length: 0\r\n\r\n"
    )
  end

  def ok_response
    @ok_response ||= RSIP::Message.parse(
      "SIP/2.0 200 OK\r\n" \
      "Via: SIP/2.0/UDP client.example.com;branch=z9hG4bK-timer\r\n" \
      "From: <sip:alice@example.com>;tag=from-tag\r\n" \
      "To: <sip:alice@example.com>;tag=to-tag\r\n" \
      "Call-ID: timer-edge@example.com\r\n" \
      "CSeq: 1 REGISTER\r\n" \
      "Content-Length: 0\r\n\r\n"
    )
  end

  def final_error_response
    @final_error_response ||= RSIP::Message.parse(
      "SIP/2.0 404 Not Found\r\n" \
      "Via: SIP/2.0/UDP client.example.com;branch=z9hG4bK-timer\r\n" \
      "From: <sip:alice@example.com>;tag=from-tag\r\n" \
      "To: <sip:alice@example.com>\r\n" \
      "Call-ID: timer-edge@example.com\r\n" \
      "CSeq: 1 REGISTER\r\n" \
      "Content-Length: 0\r\n\r\n"
    )
  end

  def ack_for_invite
    RSIP::Message.parse(
      "ACK sip:bob@example.com SIP/2.0\r\n" \
      "Via: SIP/2.0/UDP client.example.com;branch=z9hG4bK-timer\r\n" \
      "From: <sip:alice@example.com>;tag=from-tag\r\n" \
      "To: <sip:bob@example.com>;tag=to-tag\r\n" \
      "Call-ID: timer-edge@example.com\r\n" \
      "CSeq: 1 ACK\r\n" \
      "Max-Forwards: 70\r\n" \
      "Content-Length: 0\r\n\r\n"
    )
  end

  # Constructs a fresh FSM and drives it to the requested state through the
  # transition lambdas, failing loudly when a state is unreachable.
  def build_fsm(fsm_class, spec, target_state)
    request = spec[:request] == :invite ? invite : self.request
    fsm = fsm_class.new(request)

    if target_state != spec[:initial]
      transition = spec[:transitions][target_state]
      raise "no transition to :#{target_state}" unless transition

      instance_exec(fsm, &transition)
      raise "transition to :#{target_state} landed in :#{fsm.state}" if fsm.state != target_state
    end

    fsm
  end

  # RFC-grounded semantics per timer: what must happen in the guarding state
  # and what must NOT happen elsewhere.
  def verify_timer_semantics(timer, before_state, fsm, result)
    actions = result.actions.map { |a| a[:type] }
    final = fsm.state

    # In any state where the timer does not apply, firing is a no-op and the
    # state is unchanged.
    applies = case timer
              when :timer_a then before_state == :calling
              when :timer_b then %i[calling proceeding].include?(before_state)
              when :timer_d then before_state == :completed
              when :timer_m then before_state == :accepted
              when :timer_g then before_state == :completed
              when :timer_h then before_state == :completed
              when :timer_i then before_state == :confirmed
              when :timer_e then %i[trying proceeding].include?(before_state)
              when :timer_f then %i[trying proceeding].include?(before_state)
              when :timer_k then before_state == :completed
              when :timer_j then before_state == :completed
              end

    if applies
      case timer
      when :timer_b, :timer_f, :timer_h
        expect(actions).to include(:report_timeout)
        expect(final).to eq(:terminated)
      when :timer_a, :timer_e
        expect(actions).to include(:retransmit_request)
        expect(final).to eq(before_state)
      when :timer_d, :timer_m, :timer_k, :timer_i
        expect(final).to eq(:terminated)
      when :timer_g
        expect(actions).to include(:resend_last_final)
        expect(final).to eq(:completed)
      when :timer_j
        expect(final).to eq(:terminated)
      end
    else
      # Late, early, duplicate, or wrong-state firing: absorbed silently.
      expect(actions).to be_empty
      expect(final).to eq(before_state)
    end
  end
end
