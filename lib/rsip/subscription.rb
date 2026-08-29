# frozen_string_literal: true

module RSIP
  # RFC 6665 / RFC 3265 — Event subscription state machine.
  #
  # Tracks a single event subscription through its lifecycle: +:pending+ →
  # +:active+ → +:terminated+. The notifier creates a subscription when it
  # receives a SUBSCRIBE. The subscriber can refresh ('re-SUBSCRIBE' with a
  # positive Expires) or terminate (Expires: 0). The notifier pushes state
  # changes via NOTIFY.
  #
  # This is a pure state machine — no I/O, no timers.  Every event method
  # returns a {Result} value object listing actions the caller must carry out.
  #
  # == States
  # * +:pending+  — subscription requested, awaiting authorization
  # * +:active+   — subscription active, notifications flowing
  # * +:terminated+ — subscription is done
  #
  # == Usage
  #   sub = RSIP::Subscription.create(event: "presence", expires: 3600)
  #   sub.state  # => :active
  #
  #   # SUBSCRIBE refresh
  #   result = sub.subscribe_request(expires: 1800)
  #   result.actions  # => [{ type: :accept }]
  #   sub.state       # => :active
  #
  #   # SUBSCRIBE with expires=0 terminates
  #   result = sub.subscribe_request(expires: 0)
  #   sub.state       # => :terminated
  #
  #   # NOTIFY received
  #   result = sub.notify_request(subscription_state: "active")
  #   result.actions  # => [{ type: :forward_to_subscriber }]
  #
  #   # Expiry timeout
  #   result = sub.expire
  #   sub.state       # => :terminated
  class Subscription
    # Value object returned by every event method.
    #
    # @!attribute [r] state
    #   @return [Symbol] state after the transition
    # @!attribute [r] actions
    #   @return [Array<Hash>] ordered list of actions for the caller
    Result = Struct.new(:state, :actions)

    # @return [Symbol] current state (+:pending+, +:active+, or +:terminated+)
    attr_reader :state

    # @return [String] event package name (e.g. "presence", "refer", "dialog")
    attr_reader :event

    # @return [String, nil] event "id" parameter used to distinguish multiple
    #   subscriptions for the same package (RFC 6665 Section 4.4.1)
    attr_reader :event_id

    # @return [Integer, nil] current expires value in seconds
    attr_reader :expires

    # @return [String] subscription identifier (event + event_id)
    attr_reader :id

    # Creates a new Subscription in the +:active+ state.
    #
    # RFC 6665 Section 4.4.1: a SUBSCRIBE with a positive Expires creates an
    # active subscription.  If the subscription requires authorization the
    # notifier may create it in +:pending+ via {.create_pending}.
    #
    # @param event [String] event package name
    # @param event_id [String, nil] optional event package id parameter
    # @param expires [Integer, nil] subscription duration in seconds
    # @return [Subscription]
    def self.create(event:, event_id: nil, expires: nil)
      new(state: :active, event: event, event_id: event_id, expires: expires)
    end

    # Creates a new Subscription in the +:pending+ state.
    #
    # RFC 6665 Section 4.4.1: some event packages require authorization before
    # the subscription becomes active. Until authorized, the state is +:pending+.
    #
    # @param event [String] event package name
    # @param event_id [String, nil] optional event package id parameter
    # @param expires [Integer, nil] subscription duration in seconds
    # @return [Subscription]
    def self.create_pending(event:, event_id: nil, expires: nil)
      new(state: :pending, event: event, event_id: event_id, expires: expires)
    end

    # @param state [Symbol] initial state (+:pending+, +:active+, or +:terminated+)
    # @param event [String] event package name
    # @param event_id [String, nil] optional event package id
    # @param expires [Integer, nil] subscription duration in seconds
    # @raise [SIPError] if +state+ is not one of the valid states
    def initialize(state:, event:, event_id: nil, expires: nil)
      @event    = event
      @event_id = event_id
      @expires  = expires
      @state    = state.to_sym

      unless %i[pending active terminated].include?(@state)
        raise SIPError, "Invalid Subscription state: #{state}"
      end

      @id = event_id ? "#{event}:#{event_id}" : event
    end

    # Returns true when the subscription is in +:pending+ state.
    # @return [Boolean]
    def pending?
      @state == :pending
    end

    # Returns true when the subscription is in +:active+ state.
    # @return [Boolean]
    def active?
      @state == :active
    end

    # Returns true when the subscription is in +:terminated+ state.
    # @return [Boolean]
    def terminated?
      @state == :terminated
    end

    # Processes an incoming SUBSCRIBE request (refresh or termination).
    #
    # RFC 6665 Section 4.4: a SUBSCRIBE with +expires: 0+ terminates the
    # subscription. A SUBSCRIBE with a positive expires refreshes it.
    #
    # @param expires [Integer, nil] Expires value from the request
    # @return [Result]
    def subscribe_request(expires: nil)
      return Result.new(@state, []) if terminated?

      if expires.is_a?(Integer) && expires <= 0
        # RFC 6665 Section 4.4.1: Expires: 0 terminates immediately.
        @state     = :terminated
        @expires   = nil
        return Result.new(@state, [{ type: :accept }])
      end

      # Refresh: update expires, stay in current state.
      @expires = expires if expires.is_a?(Integer) && expires.positive?

      if @state == :pending
        # Subscription still pending (not yet authorized).
      else
        @state = :active
      end
      Result.new(@state, [{ type: :accept, expires: @expires }])
    end

    # Processes an incoming NOTIFY from the notifier side.
    #
    # This is called by the subscriber (the side receiving NOTIFYs) — it
    # transitions the local subscription state based on the Subscription-State
    # header in the NOTIFY request.
    #
    # RFC 6665 Section 4.1.3: the Subscription-State header values are
    # "active", "pending", "terminated".
    #
    # @param subscription_state [String] the Subscription-State value ("active",
    #   "pending", or "terminated")
    # @param expires [Integer, nil] optional expires parameter from the
    #   Subscription-State header
    # @return [Result]
    def notify_request(subscription_state:, expires: nil)
      return Result.new(@state, []) if terminated?

      case subscription_state.to_s.downcase
      when "active"
        @state   = :active
        @expires = expires || @expires
        Result.new(@state, [{ type: :forward_to_subscriber }])
      when "pending"
        @state = :pending
        Result.new(@state, [{ type: :forward_to_subscriber }])
      when "terminated"
        @state   = :terminated
        @expires = nil
        Result.new(@state, [{ type: :forward_to_subscriber }])
      else
        Result.new(@state, [])
      end
    end

    # Processes a subscription expiry (timer fires).
    #
    # RFC 6665 Section 4.1.2: a subscription expires when no refresh (SUBSCRIBE)
    # is received before the expiry time. The notifier transitions to
    # +:terminated+ and may send a NOTIFY with "Subscription-State: terminated;
    # reason=timeout".
    #
    # @return [Result]
    def expire
      return Result.new(@state, []) if terminated?

      prev_state = @state
      @state     = :terminated
      @expires   = nil

      actions = [{ type: :send_timeout_notify, prev_state: prev_state }]
      Result.new(@state, actions)
    end

    # Returns the Event header value for this subscription.
    # @return [String] e.g. "presence" or "dialog;id=abc123"
    def event_header
      event_id ? "#{event};id=#{event_id}" : event
    end

    # Returns a Hash of the subscription's full state with String keys,
    # suitable for JSON serialization and Redis storage.
    #
    # @return [Hash<String, Object>]
    def to_h
      {
        "version"  => 1,
        "state"    => @state.to_s,
        "event"    => @event,
        "event_id" => @event_id,
        "expires"  => @expires,
        "id"       => @id
      }
    end
  end
end
