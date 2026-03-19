require_relative "timer"

module RSIP
  module Transaction
    # INVITE server transaction state machine (RFC 3261 Section 17.2.1).
    #
    # Manages the server-side lifecycle of an INVITE transaction across four
    # states: +:proceeding+, +:completed+, +:confirmed+, and +:terminated+.
    #
    # This class is *pure* — it performs no I/O, spawns no threads, and holds no
    # external references.  Every state-transition method returns a {Result} value
    # object that lists the actions the caller must carry out (sending messages,
    # scheduling/cancelling timers, reporting errors).
    #
    # @example Basic UDP usage
    #   txn = RSIP::Transaction::InviteServer.new(invite_request, transport: :udp)
    #
    #   # Process the construction result — sends the automatic 100 Trying.
    #   process(txn.construction_result)
    #
    #   # TU decides to ring the caller.
    #   process(txn.send_response(response_180))
    #
    #   # TU sends a final rejection.
    #   process(txn.send_response(response_486))
    #
    #   # ACK arrives — absorb it and wait for Timer I.
    #   process(txn.receive_request(ack))
    #
    #   # Timer I fires — transaction complete.
    #   process(txn.timer_fired(:timer_i))
    class InviteServer
      # Value object returned from every public state-transition method.
      #
      # @!attribute [r] state
      #   @return [Symbol] the transaction state *after* the transition
      # @!attribute [r] actions
      #   @return [Array<Hash>] ordered list of actions for the caller to execute
      Result = Struct.new(:state, :actions, keyword_init: true)

      # @return [Symbol] current transaction state
      #   One of +:proceeding+, +:completed+, +:confirmed+, +:terminated+.
      attr_reader :state

      # @return [Symbol] transport protocol (:udp or :tcp)
      attr_reader :transport

      # Creates a new INVITE server transaction in the +:proceeding+ state.
      #
      # Per RFC 3261 Section 17.2.1 the server transaction MUST pass a 100
      # (Trying) response to the transport layer immediately.  The caller MUST
      # retrieve and process {#construction_result} after instantiation to obtain
      # this automatic action.
      #
      # @param request [RSIP::Message::SIPRequest] the received INVITE request
      # @param transport [Symbol] transport in use; +:udp+ (default) or +:tcp+
      def initialize(request, transport: :udp)
        @request          = request
        @transport        = transport
        @state            = :proceeding
        @last_provisional = nil
        @last_final       = nil
        @timer_g_interval = Timers::TIMER_G

        @construction_result = Result.new(
          state:   @state,
          actions: [{ type: :send_provisional, code: 100 }]
        )
      end

      # Returns the {Result} produced at construction time.
      #
      # Contains the automatic 100 Trying action (RFC 3261 s.17.2.1).
      # Callers MUST retrieve and process this result immediately after +new+.
      #
      # @return [Result]
      def construction_result
        @construction_result
      end

      # Returns an empty array.
      #
      # Timers for this transaction are started reactively (when a final response
      # is sent) rather than at construction time.
      #
      # @return [Array]
      def initial_timers
        []
      end

      # Processes an incoming SIP request (an INVITE retransmit or an ACK).
      #
      # RFC 3261 Section 17.2.1 defines the following behaviour:
      # * +:proceeding+ — INVITE retransmit: resend the last provisional response.
      # * +:completed+  — INVITE retransmit: resend the last final response.
      #                   ACK: move to +:confirmed+, start Timer I, cancel G & H.
      # * +:confirmed+  — ACK retransmit: ignore.
      # * +:terminated+ — ignore.
      #
      # @param request [RSIP::Message::SIPRequest] the received request
      # @return [Result]
      def receive_request(request)
        case @state
        when :proceeding
          if request.invite?
            Result.new(state: @state, actions: [{ type: :resend_last_provisional }])
          else
            Result.new(state: @state, actions: [])
          end

        when :completed
          if request.ack?
            _enter_confirmed
          elsif request.invite?
            Result.new(state: @state, actions: [{ type: :resend_last_final }])
          else
            Result.new(state: @state, actions: [])
          end

        when :confirmed
          # ACK retransmit — absorb silently (RFC 3261 s.17.2.1).
          Result.new(state: @state, actions: [])

        else
          Result.new(state: @state, actions: [])
        end
      end

      # Processes a response supplied by the transaction user (TU).
      #
      # RFC 3261 Section 17.2.1 defines the following behaviour:
      # * +:proceeding+, 1xx: stay +:proceeding+; forward to transport.
      # * +:proceeding+, 2xx: move to +:terminated+ (TU manages 2xx retransmits,
      #   RFC 3261 s.13.3.1.4); forward to transport.
      # * +:proceeding+, 3xx–6xx: move to +:completed+; start Timer G (UDP) and
      #   Timer H; forward to transport.
      # * +:completed+: reject — the final response has already been sent.
      # * other states: ignore.
      #
      # @param response [RSIP::Message::SIPResponse] the response to send
      # @return [Result]
      def send_response(response)
        return Result.new(state: @state, actions: []) unless @state == :proceeding

        code = response.status_code.to_i

        if code >= 100 && code <= 199
          @last_provisional = response
          Result.new(state: @state, actions: [{ type: :send_response, response: response }])

        elsif code >= 200 && code <= 299
          # RFC 3261 s.13.3.1.4 — TU retransmits 2xx; IST moves to terminated.
          @state = :terminated
          Result.new(state: @state, actions: [{ type: :send_response, response: response }])

        elsif code >= 300 && code <= 699
          _enter_completed(response)

        else
          Result.new(state: @state, actions: [])
        end
      end

      # Processes a timer-fired notification.
      #
      # RFC 3261 Section 17.2.1 defines the following behaviour:
      # * +:timer_g+ in +:completed+: resend last final; double interval (cap at
      #   T2); restart Timer G.
      # * +:timer_h+ in +:completed+: no ACK was received — move to
      #   +:terminated+ and report a timeout.
      # * +:timer_i+ in +:confirmed+: absorption period over — move to
      #   +:terminated+.
      # * Any timer in the wrong state: ignored.
      #
      # @param name [Symbol] the name of the fired timer
      #   (e.g. +:timer_g+, +:timer_h+, +:timer_i+)
      # @return [Result]
      def timer_fired(name)
        case name
        when :timer_g
          return Result.new(state: @state, actions: []) unless @state == :completed

          # Double the retransmit interval, cap at T2 (RFC 3261 s.17.2.1).
          @timer_g_interval = [@timer_g_interval * 2, Timers::T2].min
          new_g = Timer.new(name: :timer_g, interval_ms: @timer_g_interval)

          Result.new(
            state:   @state,
            actions: [
              { type: :resend_last_final },
              { type: :start_timer, timer: new_g }
            ]
          )

        when :timer_h
          return Result.new(state: @state, actions: []) unless @state == :completed

          # No ACK received within 64*T1 — transaction timed out (RFC 3261 s.17.2.1).
          @state = :terminated
          Result.new(state: @state, actions: [{ type: :report_timeout }])

        when :timer_i
          return Result.new(state: @state, actions: []) unless @state == :confirmed

          # ACK absorption period over — terminate (RFC 3261 s.17.2.1).
          @state = :terminated
          Result.new(state: @state, actions: [])

        else
          Result.new(state: @state, actions: [])
        end
      end

      # Processes a transport-layer error.
      #
      # Unconditionally transitions to +:terminated+ and instructs the caller to
      # report the error to the TU (RFC 3261 s.17.2.1).
      #
      # @return [Result]
      def transport_error
        @state = :terminated
        Result.new(state: @state, actions: [{ type: :report_transport_error }])
      end

      private

      # Transitions into +:completed+, stores the final response, and schedules
      # Timer G (UDP only) and Timer H.
      #
      # RFC 3261 Section 17.2.1: on sending a final (3xx–6xx) response the IST
      # starts Timer G (INVITE response retransmit, UDP only) and Timer H (wait
      # for ACK, always).
      #
      # @param response [RSIP::Message::SIPResponse] the 3xx–6xx response
      # @return [Result]
      def _enter_completed(response)
        @state            = :completed
        @last_final       = response
        @timer_g_interval = Timers::TIMER_G

        actions = [{ type: :send_response, response: response }]

        if @transport == :udp
          actions << { type: :start_timer, timer: Timer.new(name: :timer_g, interval_ms: Timers::TIMER_G) }
        end

        actions << { type: :start_timer, timer: Timer.new(name: :timer_h, interval_ms: Timers::TIMER_H) }

        Result.new(state: @state, actions: actions)
      end

      # Transitions into +:confirmed+, starts Timer I, and cancels Timers G & H.
      #
      # RFC 3261 Section 17.2.1: on receipt of ACK in :completed, the IST moves
      # to :confirmed, cancels the retransmit (G) and timeout (H) timers, and
      # starts Timer I (ACK absorption: T4 for UDP, 0 for reliable transports).
      #
      # @return [Result]
      def _enter_confirmed
        @state = :confirmed
        interval_i = @transport == :udp ? Timers::TIMER_I : 0

        Result.new(
          state:   @state,
          actions: [
            { type: :cancel_timer, name: :timer_g },
            { type: :cancel_timer, name: :timer_h },
            { type: :start_timer,  timer: Timer.new(name: :timer_i, interval_ms: interval_i) }
          ]
        )
      end
    end
  end
end
