module RSIP
  # RFC 3903: event state publication state machine.
  #
  # An Event Publication Agent (EPA) publishes event state to an Event State
  # Compositor (ESC) with PUBLISH. The ESC returns an entity-tag in SIP-ETag, and
  # later requests carry it in SIP-If-Match to refresh, modify, or remove that
  # state.
  #
  # This is a pure state machine: no I/O, no timers. Every event method returns a
  # {Result} listing the actions the caller has to perform.
  #
  # == States
  # * +:initial+    -- nothing is published
  # * +:publishing+ -- a PUBLISH request is outstanding
  # * +:published+  -- the ESC accepted the publication and supplied an entity-tag
  # * +:removed+    -- the publication was removed
  #
  # == Usage
  #   publication = RSIP::Publication.new(event: "presence", expires: 3600)
  #   result = publication.publish("<presence/>")
  #   result.actions.first[:sip_if_match] # => nil, an initial publication
  #
  #   # after a 2xx carrying SIP-ETag
  #   publication.receive_response(status: 200, etag: "abc")
  #   publication.etag # => "abc"
  class Publication
    # Value object returned by every event method.
    #
    # @!attribute [r] state
    #   @return [Symbol] state after the transition
    # @!attribute [r] actions
    #   @return [Array<Hash>] ordered list of actions for the caller
    # @!attribute [r] etag
    #   @return [String, nil] entity-tag currently held
    Result = Struct.new(:state, :actions, :etag)

    # The states the machine enters, in flow order.
    STATES = %i[initial publishing published removed].freeze

    # @return [Symbol] current state
    attr_reader :state

    # @return [String] event package name
    attr_reader :event

    # @return [String, nil] entity-tag from the most recent SIP-ETag
    attr_reader :etag

    # @return [Integer, nil] suggested publication lifetime in seconds
    attr_reader :expires

    # @param event [String] event package name (for example "presence")
    # @param expires [Integer, nil] suggested lifetime in seconds
    def initialize(event:, expires: nil)
      @state = :initial
      @event = event
      @expires = expires
      @etag = nil
      @removing = false
    end

    # Builds the initial publication request.
    #
    # RFC 3903 Section 4.2: an initial PUBLISH request MUST NOT contain a
    # SIP-If-Match header field and MUST contain a body with the published event
    # state.
    #
    # @param body [String] published event state
    # @return [Result] actions carrying one :send_publish request
    # @raise [ArgumentError] when the body is empty
    def publish(body)
      return Result.new(@state, [], @etag) unless @state == :initial
      raise ArgumentError, "an initial publication requires a body" if body.to_s.empty?

      @state = :publishing
      Result.new(@state, [publish_action(body)], @etag)
    end

    # Builds the refresh request for an existing publication.
    #
    # RFC 3903 Section 4.3: the request MUST carry SIP-If-Match with the entity-tag
    # of the publication and MUST NOT have a body, because a refresh only extends
    # the expiration time.
    #
    # @return [Result] actions carrying one :send_publish request
    def refresh
      return Result.new(@state, [], @etag) unless @state == :published

      @state = :publishing
      Result.new(@state, [publish_action(nil, :if_match => @etag)], @etag)
    end

    # Builds the request that modifies an existing publication.
    #
    # RFC 3903 Section 4.4: the request MUST carry SIP-If-Match with the entity-tag
    # and MUST contain a body with the modified event state.
    #
    # @param body [String] modified event state
    # @return [Result] actions carrying one :send_publish request
    # @raise [ArgumentError] when the body is empty
    def modify(body)
      return Result.new(@state, [], @etag) unless @state == :published
      raise ArgumentError, "modifying a publication requires a body" if body.to_s.empty?

      @state = :publishing
      Result.new(@state, [publish_action(body, :if_match => @etag)], @etag)
    end

    # Builds the request that removes an existing publication.
    #
    # RFC 3903 Section 4.5: the request MUST set Expires to 0, MUST carry
    # SIP-If-Match, and MUST NOT contain a body.
    #
    # @return [Result] actions carrying one :send_publish request
    def remove
      return Result.new(@state, [], @etag) unless @state == :published

      @removing = true
      @state = :publishing
      Result.new(@state, [publish_action(nil, :if_match => @etag, :expires => 0)], @etag)
    end

    # Processes the response to the outstanding PUBLISH request.
    #
    # RFC 3903 Section 4.3: a 2xx response carries a SIP-ETag that the EPA MUST
    # store, replacing any entity-tag it held for that event state. RFC 3903
    # Section 5: a 412 (Conditional Request Failed) means the entity-tag no longer
    # matches, so the EPA MUST discard it and SHOULD publish event state again as
    # an initial publication. A provisional response changes nothing, and any
    # other failure returns the object to a state the caller can retry from.
    #
    # @param status [Integer] response status code
    # @param etag [String, nil] SIP-ETag value from the response
    # @return [Result]
    def receive_response(status:, etag: nil)
      code = status.to_i
      return Result.new(@state, [], @etag) if code < 200

      if code == 412
        @etag = nil
        @removing = false
        @state = :initial
        return Result.new(@state, [{ :type => :initial_publication }], @etag)
      end

      code <= 299 ? accept_response(etag) : refuse_response
    end

    # Returns the full publication state with String keys.
    #
    # @return [Hash<String, Object>] version, state, event, expires, entity-tag,
    #   and whether a removal is awaiting its response
    def to_h
      {
        "version" => 1,
        "state" => @state.to_s,
        "event" => @event,
        "expires" => @expires,
        "etag" => @etag,
        "removing" => @removing
      }
    end

    # Rebuilds a Publication from the Hash produced by {#to_h}.
    #
    # A payload whose state is missing or unknown is rejected instead of being
    # restored into a state the machine never enters.
    #
    # @param hash [Hash] the Hash returned by {#to_h}
    # @return [Publication]
    # @raise [ArgumentError] when the payload carries no usable state
    def self.from_h(hash)
      state = hash["state"].to_s.to_sym
      unless STATES.include?(state)
        raise ArgumentError, "unknown publication state: #{hash['state'].inspect}"
      end

      publication = new(:event => hash["event"], :expires => hash["expires"])
      publication.instance_variable_set(:@state, state)
      publication.instance_variable_set(:@etag, hash["etag"])
      publication.instance_variable_set(:@removing, hash["removing"] || false)
      publication
    end

    private

    # Applies a 2xx response.
    #
    # RFC 3903 Section 4.3: the ESC returns the same SIP-ETag for the same event
    # state, so a response without one leaves the stored tag in place. With no
    # tag at all there is nothing to refresh, and the object stays unpublished.
    #
    # @param etag [String, nil] SIP-ETag value from the response
    # @return [Result]
    def accept_response(etag)
      if @removing
        @etag = nil
        @state = :removed
      elsif etag
        @etag = etag
        @state = :published
      else
        @state = @etag ? :published : :initial
      end
      @removing = false
      Result.new(@state, [], @etag)
    end

    # Restores a state the caller can retry from after a refusal.
    #
    # RFC 3903 leaves the outcome of a failed PUBLISH to the caller. A held
    # entity-tag means the event state still exists, so the object returns to
    # :published; otherwise it returns to :initial. A refused removal stops being
    # pending, because the publication is still there.
    #
    # @return [Result]
    def refuse_response
      @removing = false
      @state = @etag ? :published : :initial
      Result.new(@state, [], @etag)
    end

    # @param body [String, nil] event state body, nil when absent
    # @param if_match [String, nil] entity-tag for SIP-If-Match
    # @param expires [Integer, nil] suggested lifetime in seconds
    # @return [Hash] action describing the request the caller builds
    def publish_action(body, if_match: nil, expires: @expires)
      {
        :type => :send_publish,
        :event => @event,
        :sip_if_match => if_match,
        :expires => expires,
        :body => body
      }
    end
  end
end
