# frozen_string_literal: true

module RSIP
  module Transaction
    # Non-INVITE client transaction state machine (RFC 3261 Section 17.1.2).
    #
    # Implements the four-state FSM for non-INVITE requests (OPTIONS, BYE,
    # REGISTER, etc.) over both UDP and TCP transports. The machine is purely
    # functional: it has no built-in threads or timers. Callers schedule the
    # {Timer} instances returned in each {Result#actions} array and call back
    # into the machine when timers fire or responses arrive.
    #
    # @example Create a UDP OPTIONS transaction
    #   txn = RSIP::Transaction::NonInviteClient.new(request, transport: :udp)
    #   txn.initial_timers.each { |t| event_loop.schedule(t) }
    #
    # @see https://www.rfc-editor.org/rfc/rfc3261#section-17.1.2
    class NonInviteClient
      include Timers

      # Result of a state-machine event; carries the new state and a list of
      # actions the caller should perform.
      #
      # @!attribute [r] state
      #   @return [Symbol] current state after the event
      # @!attribute [r] actions
      #   @return [Array<Hash>] ordered list of action hashes
      Result = Struct.new(:state, :actions)

      # @return [Symbol] current state: +:trying+, +:proceeding+, +:completed+,
      #   or +:terminated+
      attr_reader :state

      # @return [RSIP::Message::SIPRequest] the request being sent
      attr_reader :request

      # @return [Symbol] +:udp+ or +:tcp+
      attr_reader :transport

      # Creates a new Non-INVITE client transaction.
      #
      # @param request [RSIP::Message::SIPRequest] the non-INVITE request
      # @param transport [Symbol] +:udp+ (default) or +:tcp+
      def initialize(request, transport: :udp)
        @request   = request
        @transport = transport
        @state     = :trying
        # RFC 3261 s.17.1.2.2: Timer E starts at T1 and doubles up to T2
        @timer_e_interval = T1
      end

      # Returns the timers that must be scheduled immediately after construction.
      #
      # UDP: Timer E (retransmit) + Timer F (timeout).
      # TCP: Timer F only (reliable transport — no retransmission needed).
      #
      # RFC 3261 s.17.1.2.2
      #
      # @return [Array<Timer>]
      def initial_timers
        timers = [Timer.new(name: :timer_f, interval_ms: 64 * T1)]
        timers.unshift(Timer.new(name: :timer_e, interval_ms: T1)) if udp?
        timers
      end

      # Processes an incoming SIP response.
      #
      # RFC 3261 s.17.1.2.2 — Response handling:
      #   - 1xx in :trying/:proceeding  → :proceeding; for UDP reset Timer E to T2
      #   - 2xx–6xx in :trying/:proceeding → :completed; start Timer K
      #   - any response in :completed  → absorb (retransmit absorption)
      #   - any response in :terminated → ignore
      #
      # @param response [RSIP::Message::SIPResponse] the received response
      # @return [Result]
      def receive_response(response)
        case @state
        when :trying, :proceeding
          handle_response_in_early_state(response)
        when :completed
          # RFC 3261 s.17.1.2.2: absorb retransmitted responses silently
          Result.new(@state, [])
        else
          # :terminated — ignore
          Result.new(@state, [])
        end
      end

      # Processes a timer firing event.
      #
      # RFC 3261 s.17.1.2.2 — Timer behaviour:
      #   - :timer_e in :trying     → retransmit; double interval (cap at T2); restart E
      #   - :timer_e in :proceeding → retransmit; restart E at T2 (fixed)
      #   - :timer_f in :trying/:proceeding → :terminated; report timeout
      #   - :timer_k in :completed  → :terminated
      #
      # A final response cancels Timers E and F, so a late firing of either is
      # ignored in :completed; otherwise a queued F would end the wait early.
      #
      # @param name [Symbol] timer name (e.g. +:timer_e+, +:timer_f+, +:timer_k+)
      # @return [Result]
      def timer_fired(name)
        return Result.new(@state, []) if @state == :terminated

        case name
        when :timer_e
          handle_timer_e
        when :timer_f
          handle_timer_f
        when :timer_k
          handle_timer_k
        else
          Result.new(@state, [])
        end
      end

      # Notifies the transaction of a transport-layer error.
      #
      # RFC 3261 s.17.1.2.2: any transport error moves the transaction directly
      # to :terminated.
      #
      # @return [Result]
      def transport_error
        @state = :terminated
        Result.new(@state, [{ type: :report_transport_error }])
      end

      # Returns a Hash of the transaction's full state with String keys,
      # suitable for JSON serialization and Redis storage.
      #
      # @return [Hash<String, Object>]
      def to_h
        {
          "version"          => 1,
          "state"            => @state.to_s,
          "transport"        => @transport.to_s,
          "request_method"   => @request.method,
          "timer_e_interval" => @timer_e_interval
        }
      end

      private

      # @return [Boolean]
      def udp?
        @transport == :udp
      end

      # Handles a response received in the :trying or :proceeding states.
      #
      # @param response [RSIP::Message::SIPResponse]
      # @return [Result]
      def handle_response_in_early_state(response)
        code = response.status_code.to_i

        if code >= 100 && code < 200
          # RFC 3261 s.17.1.2.2: provisional response → :proceeding
          @state = :proceeding
          actions = [{ type: :pass_to_tu, response: response }]

          if udp?
            # RFC 3261 s.17.1.2.2: reset Timer E interval to T2 on first 1xx
            @timer_e_interval = T2
            actions << { type: :cancel_timer, name: :timer_e }
            actions << { type: :start_timer, timer: Timer.new(name: :timer_e, interval_ms: T2) }
          end

          Result.new(@state, actions)
        elsif code >= 200
          # RFC 3261 s.17.1.2.2: final response → :completed; cancel Timers E
          # and F, then start Timer K
          @state = :completed
          cancels = []
          cancels << { type: :cancel_timer, name: :timer_e } if udp?
          cancels << { type: :cancel_timer, name: :timer_f }
          Result.new(@state, [
            { type: :pass_to_tu, response: response },
            *cancels,
            { type: :start_timer, timer: Timer.new(name: :timer_k, interval_ms: udp? ? T4 : 0) }
          ])
        else
          Result.new(@state, [])
        end
      end

      # Handles :timer_e in any applicable state.
      #
      # @return [Result]
      def handle_timer_e
        case @state
        when :trying
          # RFC 3261 s.17.1.2.2: double the interval, cap at T2, retransmit
          @timer_e_interval = [@timer_e_interval * 2, T2].min
          new_timer = Timer.new(name: :timer_e, interval_ms: @timer_e_interval)
          Result.new(@state, [
            { type: :retransmit_request },
            { type: :start_timer, timer: new_timer }
          ])
        when :proceeding
          # RFC 3261 s.17.1.2.2: fixed T2 retransmit interval in :proceeding
          new_timer = Timer.new(name: :timer_e, interval_ms: T2)
          Result.new(@state, [
            { type: :retransmit_request },
            { type: :start_timer, timer: new_timer }
          ])
        else
          Result.new(@state, [])
        end
      end

      # Handles :timer_f (transaction timeout).
      #
      # RFC 3261 s.17.1.2.2: Timer F fires → timeout failure; move to :terminated.
      # Once completed, Timers E and F have been cancelled; a late firing is ignored.
      #
      # @return [Result]
      def handle_timer_f
        return Result.new(@state, []) unless @state == :trying || @state == :proceeding

        @state = :terminated
        Result.new(@state, [{ type: :report_timeout }])
      end

      # Handles :timer_k in :completed state.
      #
      # RFC 3261 s.17.1.2.2: Timer K fires → :terminated (end of wait period).
      #
      # @return [Result]
      def handle_timer_k
        return Result.new(@state, []) unless @state == :completed

        @state = :terminated
        Result.new(@state, [])
      end
    end
  end
end
