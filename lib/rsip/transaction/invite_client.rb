# frozen_string_literal: true

require_relative "timer"

module RSIP
  module Transaction
    # INVITE client transaction state machine (RFC 3261 Section 17.1.1).
    #
    # Implements the pure state machine for an INVITE client transaction.
    # No threads or I/O are performed here; the caller is responsible for
    # scheduling timers and sending/receiving messages.
    #
    # == States
    # * +:calling+     – initial state; retransmitting INVITE (UDP only)
    # * +:proceeding+  – provisional response received
    # * +:completed+   – final non-2xx response received; waiting for Timer D
    # * +:terminated+  – transaction is done
    #
    # == Usage
    #   tc = RSIP::Transaction::InviteClient.new(invite_request, transport: :udp)
    #   tc.initial_timers.each { |t| schedule(t) }
    #
    #   # when a response arrives:
    #   result = tc.receive_response(response)
    #   result.actions.each { |action| handle(action) }
    #
    # @see https://www.rfc-editor.org/rfc/rfc3261#section-17.1.1
    class InviteClient
      # Result returned from every event method.
      #
      # @!attribute state
      #   @return [Symbol] current state after the event
      # @!attribute actions
      #   @return [Array<Hash>] ordered list of actions the caller must perform
      Result = Struct.new(:state, :actions, keyword_init: true)

      # @return [Symbol] current state of the transaction
      attr_reader :state

      # @return [Symbol] transport protocol in use (+:udp+ or +:tcp+)
      attr_reader :transport

      # Creates a new INVITE client transaction.
      #
      # On construction the transaction enters the +:calling+ state and begins
      # Timer A (UDP only) and Timer B.  Call {#initial_timers} to obtain the
      # {Timer} objects to schedule.
      #
      # @param request [RSIP::Message::SIPRequest] the INVITE request
      # @param transport [Symbol] +:udp+ or +:tcp+; controls retransmission
      #   and Timer D behaviour
      def initialize(request, transport: :udp)
        @request = request
        @transport = transport
        @state = :calling
        # RFC 3261 s.17.1.1.1 – Timer A starts at T1; doubles each fire (UDP only)
        @timer_a_interval = Timers::TIMER_A
      end

      # Returns the timers that must be scheduled immediately after construction.
      #
      # For UDP: Timer A (retransmit) + Timer B (timeout).
      # For TCP: Timer B only (no retransmission on reliable transports).
      #
      # @return [Array<Timer>]
      def initial_timers
        timers = [Timer.new(name: :timer_b, interval_ms: Timers::TIMER_B)]
        timers.unshift(Timer.new(name: :timer_a, interval_ms: Timers::TIMER_A)) if udp?
        timers
      end

      # Processes an incoming SIP response.
      #
      # @param response [RSIP::Message::SIPResponse] the received response
      # @return [Result]
      def receive_response(response)
        case @state
        when :calling, :proceeding
          handle_response_in_early_state(response)
        when :completed
          # RFC 3261 s.17.1.1.2 – absorb retransmitted final responses; resend ACK
          handle_response_in_completed(response)
        when :terminated
          # RFC 3261 s.17.1.1.2 – ignore all responses in terminated state
          Result.new(state: @state, actions: [])
        end
      end

      # Processes a fired timer notification.
      #
      # @param name [Symbol] the timer name (e.g. +:timer_a+, +:timer_b+, +:timer_d+)
      # @return [Result]
      def timer_fired(name)
        case name
        when :timer_a
          handle_timer_a
        when :timer_b
          handle_timer_b
        when :timer_d
          handle_timer_d
        else
          Result.new(state: @state, actions: [])
        end
      end

      # Processes a transport-layer error.
      #
      # Immediately moves the transaction to +:terminated+ regardless of current state.
      #
      # @return [Result]
      def transport_error
        # RFC 3261 s.17.1.4 – transport errors terminate the transaction
        @state = :terminated
        Result.new(state: @state, actions: [{ type: :report_transport_error }])
      end

      private

      # @return [Boolean]
      def udp?
        @transport == :udp
      end

      # Handles a response received while in +:calling+ or +:proceeding+.
      # RFC 3261 s.17.1.1.2
      #
      # @param response [RSIP::Message::SIPResponse]
      # @return [Result]
      def handle_response_in_early_state(response)
        code = response.status_code
        actions = []

        if code >= 100 && code <= 199
          # RFC 3261 s.17.1.1.2 – provisional response: move to / stay in :proceeding
          if @state == :calling
            # Cancel Timer A when entering :proceeding (stop retransmitting)
            actions << { type: :cancel_timer, name: :timer_a }
          end
          @state = :proceeding
          actions << { type: :pass_to_tu, response: response }

        elsif code >= 200 && code <= 299
          # RFC 3261 s.17.1.1.2 – 2xx: TU handles ACK; transaction terminates
          @state = :terminated
          actions << { type: :pass_to_tu, response: response }

        elsif code >= 300 && code <= 699
          # RFC 3261 s.17.1.1.2 – final non-2xx: transaction layer sends ACK
          @state = :completed
          actions << { type: :send_ack }
          actions << { type: :start_timer, timer: timer_d }
        end

        Result.new(state: @state, actions: actions)
      end

      # Handles a response received while in +:completed+.
      # RFC 3261 s.17.1.1.2 – resend ACK for retransmitted final responses.
      #
      # @param response [RSIP::Message::SIPResponse]
      # @return [Result]
      def handle_response_in_completed(response)
        code = response.status_code
        actions = []

        if code >= 300 && code <= 699
          # Retransmitted final response – resend ACK
          actions << { type: :send_ack }
        end

        Result.new(state: @state, actions: actions)
      end

      # Handles Timer A firing.
      # RFC 3261 s.17.1.1.2 – retransmit INVITE; double interval (cap at T2).
      #
      # @return [Result]
      def handle_timer_a
        return Result.new(state: @state, actions: []) unless @state == :calling

        # Retransmit the request
        actions = [{ type: :retransmit_request }]

        # Double the interval, cap at T2
        @timer_a_interval = [@timer_a_interval * 2, Timers::T2].min

        # Restart Timer A with the new (doubled) interval
        actions << { type: :start_timer, timer: Timer.new(name: :timer_a, interval_ms: @timer_a_interval) }

        Result.new(state: @state, actions: actions)
      end

      # Handles Timer B firing.
      # RFC 3261 s.17.1.1.2 – transaction timeout.
      #
      # @return [Result]
      def handle_timer_b
        return Result.new(state: @state, actions: []) unless %i[calling proceeding].include?(@state)

        # RFC 3261 s.17.1.1.2 – Timer B fires: inform TU of timeout; terminate
        @state = :terminated
        Result.new(state: @state, actions: [{ type: :report_timeout }])
      end

      # Handles Timer D firing.
      # RFC 3261 s.17.1.1.2 – move from :completed to :terminated.
      #
      # @return [Result]
      def handle_timer_d
        return Result.new(state: @state, actions: []) unless @state == :completed

        # RFC 3261 s.17.1.1.2 – Timer D fires: transaction is done
        @state = :terminated
        Result.new(state: @state, actions: [])
      end

      # Returns Timer D with the appropriate interval for the current transport.
      # UDP: 32 seconds; TCP: 0 (fire immediately / next tick).
      #
      # @return [Timer]
      def timer_d
        interval = udp? ? 32_000 : 0
        Timer.new(name: :timer_d, interval_ms: interval)
      end
    end
  end
end
