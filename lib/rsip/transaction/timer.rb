module RSIP
  module Transaction
    # RFC 3261 Appendix A timer constants for SIP transaction state machines.
    #
    # All values are in milliseconds. These constants define the base and
    # derived timer intervals used by client and server transaction state
    # machines as specified in RFC 3261 Section 17.
    #
    # The state machines themselves are pure (no built-in threading). Callers
    # receive {Timer} instances from state transitions and are responsible for
    # scheduling them in their own event loops.
    module Timers
      # @!group Base Timers (RFC 3261 Appendix A)

      # Round-trip time estimate in milliseconds.
      # @return [Integer]
      T1 = 500

      # Maximum retransmit interval for non-INVITE requests and INVITE responses,
      # in milliseconds.
      # @return [Integer]
      T2 = 4_000

      # Maximum duration a message will remain in the network, in milliseconds.
      # @return [Integer]
      T4 = 5_000

      # @!endgroup

      # @!group Derived Timers (RFC 3261 Appendix A)

      # INVITE request retransmit interval (UDP only). Doubles on each fire.
      # @return [Integer]
      TIMER_A = T1

      # INVITE client transaction timeout.
      # @return [Integer]
      TIMER_B = 64 * T1

      # Proxy INVITE transaction timeout (180 seconds).
      # @return [Integer]
      TIMER_C = 3 * 60 * 1_000

      # Wait time for retransmits of INVITE client (UDP); set to 0 for TCP.
      # @return [Integer]
      TIMER_D = 32 * 1_000

      # Wait time for retransmitted 2xx responses in the INVITE client transaction
      # accepted state (RFC 6026 Section 8.4). 64*T1 = 32 000 ms.
      # @return [Integer]
      TIMER_M = 64 * T1

      # Non-INVITE request retransmit interval. Doubles on each fire, up to T2.
      # @return [Integer]
      TIMER_E = T1

      # Non-INVITE client transaction timeout.
      # @return [Integer]
      TIMER_F = 64 * T1

      # INVITE server transaction retransmit interval. Doubles on each fire, up to T2.
      # @return [Integer]
      TIMER_G = T1

      # Wait time for ACK receipt (INVITE server transaction).
      # @return [Integer]
      TIMER_H = 64 * T1

      # Wait time for ACK retransmits (INVITE server, UDP); set to 0 for TCP.
      # @return [Integer]
      TIMER_I = T4

      # Wait time for non-INVITE request retransmits (server, UDP); set to 0 for TCP.
      # @return [Integer]
      TIMER_J = 64 * T1

      # Wait time for non-INVITE response retransmits (client, UDP); set to 0 for TCP.
      # @return [Integer]
      TIMER_K = T4

      # @!endgroup
    end

    # A value object representing a pending SIP transaction timer.
    #
    # State machine transitions return {Timer} instances. The caller is
    # responsible for scheduling the timer in their event loop and notifying
    # the state machine when it fires.
    #
    # @example Schedule a timer returned from a state transition
    #   timer = state_machine.start  # => Timer(name: :timer_a, interval_ms: 500)
    #   event_loop.schedule(timer.interval_ms) { state_machine.timer_fired(timer.name) }
    class Timer
      # @return [Symbol] the timer name, e.g. +:timer_a+
      attr_accessor :name

      # @return [Integer] milliseconds until this timer fires
      attr_accessor :interval_ms

      # Whether the caller has fired this timer.
      # @return [Boolean]
      attr_accessor :fired

      # Creates a new Timer.
      #
      # @param name [Symbol] the timer name, e.g. +:timer_a+
      # @param interval_ms [Integer] milliseconds until this timer fires
      def initialize(name:, interval_ms:)
        @name = name
        @interval_ms = interval_ms
        @fired = false
      end

      # Returns whether this timer has been fired by the caller.
      #
      # @return [Boolean]
      def fired?
        @fired
      end

      # Equality is determined by name only, so callers can locate timers by name
      # regardless of interval or fired state.
      #
      # @param other [Object] the object to compare against
      # @return [Boolean]
      def ==(other)
        other.is_a?(Timer) && name == other.name
      end
    end
  end
end
