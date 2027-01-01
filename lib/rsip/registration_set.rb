# frozen_string_literal: true

module RSIP
  # RFC 5626 Section 3 — Client-side Outbound (Registration Set).
  #
  # A registration set manages multiple flows per AOR, each with a unique reg-id
  # and +sip.instance Contact parameter.  The client establishes multiple TCP or
  # TLS connections (flows) to the registrar, one per reg-id, so that a single
  # connection failure does not lose reachability.
  #
  # RFC 5626 Section 3.1: a UA that supports outbound MUST register at least one
  # and at most N flows, each with an increasing reg-id.
  # RFC 5626 Section 4: the reg-id parameter distinguishes multiple contacts with
  # the same +sip.instance.
  #
  # This class manages the reg-id allocation and flow registration lifecycle.
  # It is pure (no I/O); callers use the Registration::Client for the wire
  # protocol.
  #
  # @example
  #   set = RSIP::RegistrationSet.new(
  #     aor: "sip:alice@example.com",
  #     instance_id: "urn:uuid:00000000-0000-0000-0000-000000000000"
  #   )
  #   set.next_reg_id   # => 1
  #   set.next_reg_id   # => 2
  #   set.active_flows  # => []
  #   set.register_flow(1)
  #   set.active_flows  # => [1]
  class RegistrationSet
    # @!attribute [r] aor
    #   @return [String] the address-of-record being registered
    # @!attribute [r] instance_id
    #   @return [String] the "+sip.instance" Contact parameter value
    # @!attribute [r] registered_flows
    #   @return [Hash{Integer => Symbol}] reg-id -> state (:active, :failed)
    # @!attribute [r] max_flows
    #   @return [Integer] maximum number of concurrent flows (default 2)
    attr_reader :aor, :instance_id, :registered_flows, :max_flows

    # Creates a new outbound registration set.
    #
    # @param aor [String] address-of-record URI string, e.g. "sip:alice@example.com"
    # @param instance_id [String] "+sip.instance" value, typically a URN UUID
    # @param max_flows [Integer] maximum concurrent flow registrations (default 2)
    def initialize(aor:, instance_id:, max_flows: 2)
      @aor              = aor
      @instance_id      = instance_id
      @max_flows        = max_flows.to_i
      @registered_flows = {}
      @next_reg_id      = 1
    end

    # Returns the reg-id for a new flow (1-based, monotonically increasing per
    # RFC 5626 Section 4.1). Returns nil when as many flows as max_flows are
    # active; a failed flow frees its slot for a replacement, which takes a new id.
    #
    # RFC 5626 Section 4.1: the reg-id is an increasing value, not an index, so it
    # is never reused. A flow that replaces a failed one therefore takes the next
    # id rather than the dead flow's id.
    #
    # @return [Integer, nil]
    def next_reg_id
      return nil if active_flows.size >= @max_flows

      rid = [@next_reg_id, @registered_flows.keys.map(&:to_i).max.to_i + 1].max
      @next_reg_id = rid + 1
      rid
    end

    # Registers a flow with the given reg-id.
    # Transitions the reg-id to +:active+ state.
    #
    # @param reg_id [Integer] the flow's reg-id
    # @return [self]
    # @raise [SIPError] if the reg-id is already registered, not positive, or no
    #   capacity for another concurrent flow remains
    def register_flow(reg_id)
      rid = reg_id.to_i
      if @registered_flows.key?(rid)
        raise SIPError, "reg-id #{rid} is already registered"
      end
      raise SIPError, "reg-id #{rid} must be positive" unless rid.positive?
      if active_flows.size >= @max_flows
        raise SIPError, "reg-id #{rid} exceeds the flow capacity of #{@max_flows}"
      end

      @registered_flows[rid] = :active
      self
    end

    # Marks a flow as failed (RFC 5626 Section 4.2: flow failure).
    # The flow remains registered but marked failed. The caller should attempt
    # to re-register with a new reg-id.
    #
    # @param reg_id [Integer] the failed flow's reg-id
    # @return [self]
    # @raise [SIPError] if the reg-id is not registered
    def mark_flow_failed(reg_id)
      rid = reg_id.to_i
      unless @registered_flows.key?(rid)
        raise SIPError, "reg-id #{rid} is not registered"
      end

      @registered_flows[rid] = :failed
      self
    end

    # Removes a flow from the set (RFC 5626 Section 4.2: de-registration).
    #
    # @param reg_id [Integer] the flow to remove
    # @return [self]
    # @raise [SIPError] if the reg-id is not registered
    def remove_flow(reg_id)
      rid = reg_id.to_i
      unless @registered_flows.key?(rid)
        raise SIPError, "reg-id #{rid} is not registered"
      end

      @registered_flows.delete(rid)
      self
    end

    # Returns an Array of reg-id values for flows in +:active+ state.
    # @return [Array<Integer>]
    def active_flows
      @registered_flows.select { |_rid, state| state == :active }.keys.sort
    end

    # Returns an Array of reg-id values for flows in +:failed+ state.
    # @return [Array<Integer>]
    def failed_flows
      @registered_flows.select { |_rid, state| state == :failed }.keys.sort
    end

    # Returns the total number of registered flows (active + failed).
    # @return [Integer]
    def flow_count
      @registered_flows.size
    end

    def reachable?
      active_flows.any?
    end

    # Returns a Hash of the registration set's state with String keys,
    # suitable for JSON serialization and Redis storage.
    #
    # @return [Hash<String, Object>]
    def to_h
      {
        "version"          => 1,
        "aor"              => @aor,
        "instance_id"      => @instance_id,
        "max_flows"        => @max_flows,
        "registered_flows" => @registered_flows.transform_keys(&:to_s).transform_values(&:to_s),
        "next_reg_id"      => @next_reg_id
      }
    end

    # Reconstruct a RegistrationSet from the Hash produced by {#to_h}.
    # RFC 5626 Section 3: registration set reconstruction for persistence.
    #
    # @param h [Hash] the Hash returned by {#to_h}
    # @return [RegistrationSet]
    def self.from_h(h)
      obj = new(
        :aor         => h["aor"],
        :instance_id => h["instance_id"],
        :max_flows   => h["max_flows"]
      )
      # Restore private state that the constructor initializes to empty/defaults.
      obj.instance_variable_set(:@registered_flows,
        h["registered_flows"].transform_keys(&:to_i).transform_values(&:to_sym))
      obj.instance_variable_set(:@next_reg_id, h["next_reg_id"] || 1)
      obj
    end
  end
end
