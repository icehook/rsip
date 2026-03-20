module RSIP
  class Agent
    # Supported public callback event names.
    #
    # @return [Array<Symbol>]
    SUPPORTED_EVENTS = %i[
      registered
      registration_failed
      message
      message_sent
      message_failed
      unregistered
      transport_up
      transport_down
    ].freeze

    # @return [Array<Hash>] captured handler failures (event, class, message, time)
    attr_reader :handler_errors

    # Register an event callback.
    #
    # @param event_name [Symbol, String] one of {SUPPORTED_EVENTS}
    # @yield callback payload (event dependent)
    # @return [RSIP::Agent] self
    # @raise [RSIP::SIPError] for unsupported event names or missing block
    def on(event_name, &block)
      raise RSIP::SIPError, "Event handler block is required" unless block

      event = normalize_event(event_name)
      @state_mutex.synchronize do
        @event_handlers[event] ||= []
        @event_handlers[event] << block
      end

      self
    end

    # Dispatch an event immediately in the current thread.
    #
    # Handler exceptions are captured and do not interrupt remaining handlers.
    #
    # @param event_name [Symbol, String]
    # @param args [Array<Object>] payload args passed to each handler
    # @return [nil]
    def emit(event_name, *args)
      event = normalize_event(event_name)
      handlers = @state_mutex.synchronize { Array(@event_handlers[event]).dup }

      handlers.each do |handler|
        begin
          handler.call(*args)
        rescue StandardError => e
          log_handler_error(event, e)
        end
      end

      nil
    end

    # Queue an event for dispatch from the agent run-loop thread.
    #
    # @param event_name [Symbol, String]
    # @param args [Array<Object>] payload args passed to each handler
    # @return [nil]
    def emit_async(event_name, *args)
      event = normalize_event(event_name)
      @state_mutex.synchronize do
        @event_queue << [event, args]
        @state_cv.broadcast
      end

      nil
    end

    private

    def initialize_event_state
      @event_handlers = {}
      @event_queue = []
      @handler_errors = []
    end

    def drain_events
      events = @state_mutex.synchronize do
        queued = @event_queue.dup
        @event_queue.clear
        queued
      end

      events.each do |event_name, args|
        emit(event_name, *args)
      end
    end

    def normalize_event(event_name)
      event = event_name.to_sym
      return event if SUPPORTED_EVENTS.include?(event)

      raise RSIP::SIPError, "Unsupported event: #{event_name}"
    end

    def log_handler_error(event_name, error)
      @state_mutex.synchronize do
        @handler_errors << {
          :event => event_name,
          :error => error.class.name,
          :message => error.message,
          :time => Time.now
        }
      end
    end
  end
end
