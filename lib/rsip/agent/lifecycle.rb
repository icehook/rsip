module RSIP
  # Minimal Agent runtime shell for lifecycle, callbacks, and outbound messaging.
  #
  # This class currently provides a thread-safe event/command loop used by
  # Agent tier features. Networking/reactor wiring is pluggable and can be
  # layered on top by transport integration code.
  class Agent
    # @return [RSIP::Agent::Configuration, nil] configuration object used by the agent
    attr_reader :configuration

    # @param configuration [RSIP::Agent::Configuration, nil] validated agent configuration
    def initialize(configuration = nil)
      @configuration = configuration
      @state_mutex = Mutex.new
      @state_cv = ConditionVariable.new
      @running = false
      @stop_requested = false
      @runner_thread = nil
      initialize_event_state
      initialize_message_state
    end

    # @return [Boolean] true when the run loop is active
    def running?
      @state_mutex.synchronize { @running == true }
    end

    # Starts the agent run loop in the current thread and blocks until {#stop}.
    #
    # @return [nil]
    def run
      @state_mutex.synchronize do
        @running = true
        @stop_requested = false
        @state_cv.broadcast
      end

      loop do
        should_stop = @state_mutex.synchronize do
          if @stop_requested
            true
          else
            @state_cv.wait(@state_mutex, 0.05)
            @stop_requested
          end
        end
        drain_commands
        drain_events
        break if should_stop
      end

      nil
    ensure
      @state_mutex.synchronize do
        @running = false
        @runner_thread = nil if @runner_thread == Thread.current
        @state_cv.broadcast
      end
    end

    # Starts the agent run loop in a background thread.
    #
    # Returns the existing runner thread if already started.
    #
    # @return [Thread]
    def start
      existing = @state_mutex.synchronize { @runner_thread }
      return existing if existing && existing.alive?

      thread = Thread.new { run }
      @state_mutex.synchronize do
        @runner_thread = thread
        until @running
          @state_cv.wait(@state_mutex, 0.01)
        end
      end
      thread
    end

    # Signals the run loop to stop and optionally waits for thread completion.
    #
    # Safe to call multiple times and from external threads.
    #
    # @param timeout [Numeric, nil] optional join timeout in seconds
    # @return [nil]
    def stop(timeout = nil)
      thread = @state_mutex.synchronize do
        @stop_requested = true
        @state_cv.broadcast
        @runner_thread
      end

      if thread && thread != Thread.current
        timeout.nil? ? thread.join : thread.join(timeout)
      end

      nil
    end

    # Override inspect to prevent credential leakage in debug output
    def inspect
      "#<#{self.class}:#{format('0x%016x', object_id)} running=#{running?}>"
    end
  end

  module AgentInspect
    # Override inspect to prevent credential leakage in debug output
    def inspect
      "#<#{self.class}:#{format('0x%016x', object_id)} running=#{running?}>"
    end
  end

  Agent.prepend(AgentInspect)
end
