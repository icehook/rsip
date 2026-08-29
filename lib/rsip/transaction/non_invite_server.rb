# frozen_string_literal: true

module RSIP
  module Transaction
    # Non-INVITE server transaction state machine (RFC 3261 Section 17.2.2).
    #
    # Manages the lifecycle of a non-INVITE server transaction through states
    # +:trying+, +:proceeding+, +:completed+, and +:terminated+. The machine is
    # pure: it performs no I/O and spawns no threads. Callers receive {Result}
    # values whose +actions+ array describes work to perform (sending responses,
    # scheduling timers, reporting errors).
    #
    # @example Typical UDP flow
    #   tx = RSIP::Transaction::NonInviteServer.new(request, transport: :udp)
    #   result = tx.send_response(trying_response)   # => proceeding, schedule nothing
    #   result = tx.send_response(ok_response)       # => completed, start Timer J
    #   # ... event loop fires Timer J ...
    #   result = tx.timer_fired(:timer_j)            # => terminated
    class NonInviteServer
      # Encapsulates the outcome of a single state-machine event.
      #
      # @!attribute [r] state
      #   @return [Symbol] the transaction state after the event
      # @!attribute [r] actions
      #   @return [Array<Hash>] ordered list of actions the caller must perform
      Result = Struct.new(:state, :actions)

      # @return [Symbol] current transaction state
      attr_reader :state

      # @return [Symbol] transport protocol in use (+:udp+ or +:tcp+)
      attr_reader :transport

      # @return [RSIP::Message::SIPRequest] the request that opened this transaction
      attr_reader :request

      # @return [RSIP::Message::SIPResponse, nil] most recent provisional response sent
      attr_reader :last_provisional

      # @return [RSIP::Message::SIPResponse, nil] final response sent (set once)
      attr_reader :last_final

      # Creates a new Non-INVITE server transaction in the +:trying+ state.
      #
      # @param request [RSIP::Message::SIPRequest] the triggering SIP request
      # @param transport [Symbol] +:udp+ or +:tcp+ (default: +:udp+)
      def initialize(request, transport: :udp)
        @request = request
        @transport = transport
        @state = :trying
        @last_provisional = nil
        @last_final = nil
      end

      # Returns the set of timers that must be started immediately upon creation.
      #
      # For the Non-INVITE server transaction, no timers are started at creation
      # time (RFC 3261 s.17.2.2).
      #
      # @return [Array] always empty
      def initial_timers
        []
      end

      # Handles receipt of a retransmitted request.
      #
      # RFC 3261 s.17.2.2: While in +:trying+, the TU has not yet responded so
      # there is nothing to resend.  While in +:proceeding+, the last provisional
      # response is resent.  While in +:completed+, the last final response is
      # resent.  In +:terminated+ the event is silently ignored.
      #
      # @param request [RSIP::Message::SIPRequest] the retransmitted request
      # @return [Result]
      def receive_request(request)
        case @state
        when :trying
          # TU has not responded yet; no action (RFC 3261 s.17.2.2)
          Result.new(@state, [])
        when :proceeding
          # Resend last provisional response (RFC 3261 s.17.2.2)
          Result.new(@state, [{ type: :resend_last_provisional }])
        when :completed
          # Resend last final response (RFC 3261 s.17.2.2)
          Result.new(@state, [{ type: :resend_last_final }])
        when :terminated
          Result.new(@state, [])
        end
      end

      # Handles a response provided by the Transaction User (TU).
      #
      # RFC 3261 s.17.2.2:
      # - A 1xx provisional response in +:trying+ or +:proceeding+ moves the
      #   machine to +:proceeding+ and triggers a +send_response+ action.
      # - A 2xx–6xx final response in +:trying+ or +:proceeding+ moves the
      #   machine to +:completed+, triggers a +send_response+ action, and starts
      #   Timer J.
      # - In +:completed+ the final has already been sent; the event is rejected.
      # - In +:terminated+ the event is silently ignored.
      #
      # @param response [RSIP::Message::SIPResponse] the response to send
      # @return [Result]
      def send_response(response)
        case @state
        when :trying, :proceeding
          if provisional?(response)
            @last_provisional = response
            @state = :proceeding
            Result.new(@state, [{ type: :send_response, response: response }])
          else
            @last_final = response
            @state = :completed
            timer_j = build_timer_j
            Result.new(
              @state,
              [
                { type: :send_response, response: response },
                { type: :start_timer, timer: timer_j }
              ]
            )
          end
        when :completed
          # Final already sent; reject duplicate (RFC 3261 s.17.2.2)
          Result.new(@state, [])
        when :terminated
          Result.new(@state, [])
        end
      end

      # Handles a timer firing event.
      #
      # RFC 3261 s.17.2.2:
      # - +:timer_j+ in +:completed+: transition to +:terminated+.
      #
      # @param name [Symbol] the timer name (e.g. +:timer_j+)
      # @return [Result]
      def timer_fired(name)
        case name
        when :timer_j
          if @state == :completed
            # RFC 3261 s.17.2.2: Timer J fires → enter Terminated state
            @state = :terminated
          end
          Result.new(@state, [])
        else
          Result.new(@state, [])
        end
      end

      # Handles a transport-layer error.
      #
      # RFC 3261 s.17.2.4: Any transport error immediately terminates the
      # transaction and reports the error to the TU.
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
          "version"        => 1,
          "state"          => @state.to_s,
          "transport"      => @transport.to_s,
          "request_method" => @request.method
        }
      end

      private

      # Returns true if +response+ is a 1xx provisional response.
      #
      # @param response [RSIP::Message::SIPResponse]
      # @return [Boolean]
      def provisional?(response)
        response.status_code >= 100 && response.status_code <= 199
      end

      # Builds a Timer J instance with the correct interval for the current transport.
      #
      # RFC 3261 Appendix A / s.17.2.2:
      # - UDP: 64 * T1 = 32 000 ms
      # - TCP (reliable): 0 ms
      #
      # @return [Timer]
      def build_timer_j
        interval = @transport == :udp ? Timers::TIMER_J : 0
        Timer.new(name: :timer_j, interval_ms: interval)
      end
    end
  end
end
