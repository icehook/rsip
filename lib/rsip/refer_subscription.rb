# frozen_string_literal: true

module RSIP
  # RFC 3515 Section 2.4.2 — Implicit subscription created by a REFER request.
  #
  # When a UAC sends a REFER, it implicitly creates a subscription to the
  # "refer" event package (RFC 3515 Section 5) from the referred party (the
  # transferee). This subscription generates NOTIFY requests that report the
  # outcome of the referral (call transfer status).
  #
  # RFC 3515 Section 2.4.2: REFER creates an implicit subscription (unless
  # suppressed with "Refer-Sub: false" per RFC 4488 Section 2).
  # RFC 3515 Section 5.2: the subscription reports its state via NOTIFY bodies.
  #
  # This class models that subscription lifecycle as a pure state machine —
  # no I/O, no timers. It tracks the referral target, the event-package header
  # values to place in NOTIFY requests, and the subscription expiration.
  #
  # @example Track a REFER from the referrer (transferee) side
  #   sub = RSIP::ReferSubscription.create(
  #     refer_call_id: "Y1T2nL3",
  #     refer_to: "sip:carol@chipmantown.com",
  #     referrer_call_id: "A2T1h3",
  #     expires: 300
  #   )
  #   sub.state        # => :active
  #   sub.event_header  # => "refer;id=Y1T2nL3"
  #   sub.accepted!     # REFER returned 2xx
  #   sub.done!         # transfer completed
  #   sub.state        # => :terminated
  class ReferSubscription
    # @!attribute [r] state
    #   @return [Symbol] +:active+ or +:terminated+
    # @!attribute [r] refer_to
    #   @return [String, nil] the Refer-To URI the referee must contact
    # @!attribute [r] refer_call_id
    #   @return [String, nil] the Call-ID of the REFER request (event package id)
    # @!attribute [r] referrer_call_id
    #   @return [String, nil] the Call-ID of the original dialog (the caller of REFER)
    # @!attribute [r] expires
    #   @return [Integer, nil] subscription lifetime in seconds (RFC 6665 / RFC 3515)
    attr_reader :state, :refer_to, :refer_call_id, :referrer_call_id, :expires

    # Creates a new implicit REFER subscription in the +:active+ state.
    #
    # @param refer_call_id [String] Call-ID of the REFER request; used as the
    #   event-package "id" parameter
    # @param refer_to [String] the Refer-To target URI
    # @param referrer_call_id [String, nil] the Call-ID of the dialog on which the
    #   REFER was sent (used for routing NOTIFYs)
    # @param expires [Integer, nil] subscription expiration in seconds
    # @return [ReferSubscription]
    def self.create(refer_call_id:, refer_to:, referrer_call_id: nil, expires: nil)
      new(refer_call_id: refer_call_id, refer_to: refer_to,
          referrer_call_id: referrer_call_id, expires: expires, state: :active)
    end

    # @param refer_call_id [String] Call-ID of the REFER request
    # @param refer_to [String] the Refer-To target URI
    # @param referrer_call_id [String, nil] originating dialog Call-ID
    # @param expires [Integer, nil] subscription expiration in seconds
    # @param state [Symbol] initial state (+:active+ or +:terminated+)
    # @raise [SIPError] if +state+ is not +:active+ or +:terminated+
    def initialize(refer_call_id:, refer_to:, referrer_call_id: nil, expires: nil, state: :active)
      @refer_call_id    = refer_call_id
      @refer_to         = refer_to
      @referrer_call_id = referrer_call_id
      @expires          = expires
      @state            = state.to_sym

      return if %i[active terminated].include?(@state)

      raise SIPError, "Invalid ReferSubscription state: #{state}"
    end

    # Returns true when this subscription is active.
    # @return [Boolean]
    def active?
      @state == :active
    end

    # Returns true when this subscription is terminated.
    # @return [Boolean]
    def terminated?
      @state == :terminated
    end

    # Marks the subscription as having been accepted (the REFER returned 2xx).
    # Transitions +:active+ -> +:active+ (idempotent); raises if terminated.
    #
    # @return [self]
    # @raise [SIPError] if the subscription is already terminated
    def accepted!
      raise SIPError, "Cannot accept terminated ReferSubscription" if terminated?

      self
    end

    # Marks the referral as complete or failed, terminating the subscription.
    # Idempotent: calling on an already-terminated subscription is a no-op.
    #
    # @return [self]
    def done!
      @state = :terminated
      self
    end

    # Returns the Event header value for NOTIFY requests generated for this
    # subscription (RFC 3515 Section 5.1.2).
    #
    # @return [String] e.g. "refer" or "refer;id=Y1T2nL3"
    def event_header
      refer_call_id ? "refer;id=#{refer_call_id}" : "refer"
    end

    # Returns the Event header value (alias for {#event_header}).
    # @return [String]
    def event
      event_header
    end

    # Returns a NOTIFY body reporting the subscription state, following the
    # "refer" event package data format (RFC 3515 Section 5.2).
    #
    # @param refer_status [Integer, nil] the most recent status code of the
    #   REFER transaction (e.g. 200, 486)
    # @param refer_reason [String, nil] optional reason phrase
    # @return [String] NOTIFY body string
    def notify_data(refer_status = nil, refer_reason = nil)
      lines = []
      lines << "sipfrag: SIP/2.0 " if refer_status
      lines << if refer_status
                 "#{refer_status} #{refer_reason || RSIP::RESPONSE_CODES[refer_status].to_s}"
               else
                 "active"
               end
      lines.join
    end

    # Returns whether this implicit subscription should be suppressed, i.e.
    # whether the per-request "Refer-Sub" state disables it.
    # Always false here; callers use {.suppressed?} before creation.
    # @return [Boolean]
    def suppressed?
      false
    end

    # Builds the Subscription-State header value for a NOTIFY.
    #
    # @param terminated_reason [String, nil] reason for termination ("noresource",
    #   "rejected", "deactivated", "timeout", "giveup") when terminated
    # @return [String] e.g. "active;expires=300" or "terminated;reason=noresource"
    def subscription_state_header(terminated_reason = nil)
      if terminated?
        base = "terminated"
        terminated_reason ? "#{base};reason=#{terminated_reason}" : base
      else
        expires ? "active;expires=#{expires}" : "active"
      end
    end

    # Returns whether the referrer chose to suppress the implicit subscription
    # via "Refer-Sub: false" (RFC 4488 Section 2).
    # @param request [RSIP::Message::SIPRequest] the REFER request
    # @return [Boolean] true when Refer-Sub is false
    def self.suppressed?(request)
      headers = request.headers_by_key("refer-sub")
      return false if headers.nil? || headers.empty?

      pv = headers.first.parsed_value
      # ReferSubHeader wraps a Boolean (true => "true", false => "false").
      return false unless pv

      obj = pv.object
      obj.is_a?(FalseClass) || obj == false || obj.to_s.downcase == "false"
    end

    # Returns a Hash of the subscription's full state with String keys,
    # suitable for JSON serialization and Redis storage.
    #
    # @return [Hash<String, Object>]
    def to_h
      {
        "version"          => 1,
        "state"            => @state.to_s,
        "refer_to"         => @refer_to,
        "refer_call_id"    => @refer_call_id,
        "referrer_call_id" => @referrer_call_id,
        "expires"          => @expires
      }
    end
  end
end
