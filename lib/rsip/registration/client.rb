require "rsip/registration/digest_handshake"
require "rsip/registration/response_reader"
require_relative "snapshot"
require "securerandom"

module RSIP
  module Registration
    # Registration client state machine.
    #
    # Implements a pure state machine for REGISTER lifecycle management.
    # No I/O or scheduling is performed directly; the caller executes returned actions.
    #
    # State flow:
    # :unregistered -> :registering -> :registered -> :refreshing -> :registered
    # :registered -> :unregistering -> :unregistered
    #
    # RFC 3261 Section 10.3: a refused refresh or removal leaves the prior binding
    # in place until it expires, so the machine returns to :registered while one is
    # still valid and reports :registration_failed or :unregister_failed with it.
    class Client
      Result = Struct.new(:state, :actions)

      DEFAULT_EXPIRES = 3600
      DEFAULT_MAX_AUTH_RETRIES = 3
      REGISTER_METHOD = "REGISTER"
      # RFC 3261 Section 10.2: a lifetime below this is short for the client, which
      # reports it; the granted value still governs the refresh interval.
      MIN_EXPIRES = 60
      # RFC 3261 Section 22.4: Authorization answers a 401, Proxy-Authorization a 407.
      AUTHORIZATION_HEADER = "Authorization".freeze
      PROXY_AUTHORIZATION_HEADER = "Proxy-Authorization".freeze

      # The states the machine enters, in flow order.
      STATES = %i[unregistered registering registered refreshing unregistering].freeze

      attr_reader :state, :contact_uri

      # Returns the Service-Route values from the most recent 200 class response
      # to REGISTER, in the order that response carried them.
      #
      # RFC 3608 Section 6.1: the UA stores the Service-Route header field in
      # association with the registration, updates it from the latest 200 class
      # response, clears it when that response carries no such header field, and
      # preserves the order of multiple header fields or values.
      #
      # @return [Array<String>] route URI strings, empty when no service route is
      #   known for the current registration
      attr_reader :service_route

      # @param options [Hash]
      # @option options [String] :contact_uri the Contact this client registers, so
      #   a response listing several bindings is read for the client's own. Without
      #   it, bindings carrying this client's +sip.instance and reg-id are used.
      def initialize(options = {})
        options = (options || {}).with_indifferent_access
        @state = :unregistered
        @default_expires = options[:default_expires] || DEFAULT_EXPIRES
        @max_auth_retries = options[:max_auth_retries] || DEFAULT_MAX_AUTH_RETRIES
        @username = options[:username]
        @password = options[:password]
        @register_uri = options[:register_uri] || "sip:registrar.invalid"
        @contact_uri = options[:contact_uri]
        @sip_instance = options[:sip_instance] || "urn:uuid:#{SecureRandom.uuid}"
        @reg_id = options[:reg_id] || 1
        @auth_retries = 0
        @last_expires = @default_expires
        @refresh_queued = false
        @cseq = 1
        @authorization = nil
        @authorization_header = nil
        @call_id = "reg-#{SecureRandom.hex(8)}@rsip"
        @last_short = false
        @outbound_supported = false
        @service_route = []
        @granted_at = nil
        @register_expires = nil
        @register_uri_id = nil
        @operation_expires = nil
        @recoverable = false
      end

      def outbound_supported?
        @outbound_supported == true
      end

      def registered?
        @state == :registered
      end

      def unregistering?
        @state == :unregistering
      end

      # @param expires [Integer, nil] lifetime to request, the default when nil
      def register(expires = nil)
        requested_expires = expires || @default_expires

        case @state
        when :unregistered
          @state = :registering
          @recoverable = false
          @register_expires = requested_expires
          Result.new(@state, [send_register_action(requested_expires)])
        when :registering
          @refresh_queued = true
          Result.new(@state, [])
        when :registered
          @state = :refreshing
          @operation_expires = requested_expires
          @recoverable = true
          Result.new(@state, [send_register_action(requested_expires)])
        when :refreshing
          Result.new(@state, [])
        else
          Result.new(@state, [])
        end
      end

      # RFC 3261 Section 10.2.2: removal registers the binding again with zero
      # lifetime. RFC 5626 Section 4.1: it names the same instance and reg-id, so
      # only this client's binding is withdrawn.
      #
      def unregister
        return Result.new(@state, []) unless %i[registered refreshing].include?(@state)

        @state = :unregistering
        @operation_expires = 0
        @recoverable = true
        Result.new(@state, [send_unregister_action])
      end

      # @param name [Symbol] timer name
      def timer_fired(name)
        return Result.new(@state, []) unless name == :refresh_timer
        return Result.new(@state, []) unless @state == :registered

        @state = :refreshing
        @operation_expires = @last_expires
        @recoverable = true
        Result.new(@state, [send_register_action(@last_expires)])
      end

      # @param response [Object] the REGISTER response
      # @param now [Time] clock reading used to date the granted lifetime
      def receive_response(response, now: nil)
        code = response.status_code.to_i

        if code == 401 || code == 407
          return handle_auth_challenge(response)
        end

        return handle_success(response, now) if code >= 200 && code <= 299
        return Result.new(@state, []) if code < 300

        handle_refusal(code, now)
      end

      # Returns a Hash of the client's full state with String keys,
      # suitable for JSON serialization and Redis storage.
      #
      # Neither the password nor the computed authorization value is part of the
      # exported state: the store this Hash is meant for (JSON, Redis) would then
      # hold a credential at rest after a registration expires. Supply the password
      # to {.from_h} to answer later challenges.
      #
      # @return [Hash<String, Object>]
      def to_h
        {
          "version" => Snapshot::VERSION,
          "state" => @state.to_s,
          "default_expires" => @default_expires,
          "max_auth_retries" => @max_auth_retries,
          "username" => @username,
          "register_uri" => @register_uri,
          "contact_uri" => @contact_uri,
          "sip_instance" => @sip_instance,
          "reg_id" => @reg_id,
          "auth_retries" => @auth_retries,
          "last_expires" => @last_expires,
          "refresh_queued" => @refresh_queued,
          "cseq" => @cseq,
          "call_id" => @call_id,
          "last_short" => @last_short,
          "outbound_supported" => @outbound_supported,
          "service_route" => @service_route,
          "granted_at" => @granted_at&.to_i,
          "register_expires" => @register_expires,
          "register_uri_id" => @register_uri_id,
          "operation_expires" => @operation_expires,
          "recoverable" => @recoverable
        }
      end

      # Reconstruct a Client from the Hash produced by {#to_h}.
      #
      # Every supported version is accepted; any other version is rejected. A
      # version 1 snapshot is explicit about the password it stored, so migrating
      # one requires that password to be supplied and never drops it silently. A
      # version 1 or 2 snapshot may hold an interrupted operation whose binding is
      # still in effect; it is recovered as :registered only while the grant it
      # recorded is unexpired, and as :unregistered otherwise, so a restart neither
      # abandons a live binding nor replays a request the registrar already
      # answered. A stored authorization value is never restored: the next
      # challenge is answered from the password supplied here.
      #
      # @param hash [Hash] the Hash returned by {#to_h}
      # @param password [String, nil] credential used to answer later challenges
      # @param now [Time] clock reading used to evaluate a recorded grant
      # @return [Client]
      # @raise [ArgumentError] if the snapshot version, state, or credential migration is invalid
      def self.from_h(hash, password: nil, now: nil)
        state = Snapshot.state(hash, password: password, states: STATES)
        recoverable = hash["recoverable"] == true && %i[refreshing unregistering].include?(state)
        state = recovered_state(hash, now) if recoverable
        # An interrupted initial registration has no binding to recover, so the
        # machine restarts it rather than resuming a request nobody can answer.
        state = :unregistered if state == :registering

        obj = new(
          :default_expires => hash["default_expires"],
          :max_auth_retries => hash["max_auth_retries"],
          :username => hash["username"],
          :password => password,
          :register_uri => hash["register_uri"],
          :contact_uri => hash["contact_uri"],
          :sip_instance => hash["sip_instance"],
          :reg_id => hash["reg_id"]
        )
        # Restore state the constructor hardcodes or auto-generates.
        obj.instance_variable_set(:@state,              state)
        obj.instance_variable_set(:@call_id,            hash["call_id"]) if hash["call_id"]
        obj.instance_variable_set(:@cseq,               hash["cseq"] || 1)
        obj.instance_variable_set(:@outbound_supported, hash["outbound_supported"] || false)
        obj.instance_variable_set(:@service_route,      hash["service_route"] || [])
        # An interrupted operation is not resumed: the registration starts over.
        obj.instance_variable_set(:@operation_expires,  nil)
        return obj unless state == :registered

        obj.instance_variable_set(:@auth_retries,     hash["auth_retries"] || 0)
        obj.instance_variable_set(:@last_expires,     hash["last_expires"] || hash["default_expires"])
        obj.instance_variable_set(:@refresh_queued,   hash["refresh_queued"] || false)
        obj.instance_variable_set(:@last_short,       hash["last_short"] || hash["last_clamped"] || false)
        obj.instance_variable_set(:@granted_at,       hash["granted_at"])
        obj.instance_variable_set(:@register_expires, hash["register_expires"])
        obj.instance_variable_set(:@register_uri_id,  hash["register_uri_id"])
        obj
      end

      # RFC 3261 Section 10.3: a binding is in effect until the lifetime the
      # registrar granted has run out. A snapshot that recorded no grant start is
      # treated as expired, because the remaining lifetime is unknown.
      def self.recovered_state(hash, now)
        granted_at = hash["granted_at"]
        lifetime = hash["last_expires"].to_i
        return :unregistered if granted_at.nil? || lifetime <= 0

        elapsed = (now || Time.now).to_i - granted_at.to_i
        elapsed < lifetime ? :registered : :unregistered
      end
      private_class_method :recovered_state

      private

      def handle_auth_challenge(response)
        status = response.status_code.to_i
        challenge = ResponseReader.challenge(response, :status => status)
        return Result.new(@state, []) unless %i[registering refreshing unregistering].include?(@state)

        @auth_retries += 1

        return unanswered_challenge(challenge, :registration_failed) if @auth_retries > @max_auth_retries

        # RFC 7616 Section 3.7: a challenge the client cannot answer is an
        # authentication failure, so it counts against the same budget as a
        # rejected answer rather than being retried without credentials forever.
        @authorization = DigestHandshake.authorization(
          challenge,
          :username => @username,
          :password => @password,
          :uri => @register_uri,
          :method => REGISTER_METHOD
        )
        return unanswered_challenge(challenge, :registration_failed) if @authorization.nil?

        @authorization_header = status == 407 ? PROXY_AUTHORIZATION_HEADER : AUTHORIZATION_HEADER
        send_action = @state == :unregistering ? send_unregister_action : send_register_action(@operation_expires)

        Result.new(@state, [registration_challenge_action(challenge), send_action])
      end

      def unanswered_challenge(challenge, reason)
        settled = settle(nil, reason)
        Result.new(settled.state, [registration_challenge_action(challenge), *settled.actions])
      end

      def registration_challenge_action(challenge)
        { :type => :registration_challenge, :challenge => challenge }
      end

      # RFC 3261 Section 10.3: the registrar's final response ends the operation.
      # A binding already in effect keeps running until it expires, so the machine
      # returns to :registered with the remaining lifetime while one is left.
      def settle(now, reason)
        now ||= Time.now
        previous = @state
        @operation_expires = nil
        @refresh_queued = false
        @authorization = nil
        @authorization_header = nil
        @auth_retries = 0

        failed = { :type => reason }
        failed[:operation] = previous == :refreshing ? :refresh : :register unless previous == :unregistering

        unless %i[refreshing unregistering].include?(previous)
          @state = :unregistered
          @service_route = []
          @granted_at = nil
          return Result.new(@state, [failed])
        end

        remaining = remaining_lifetime(now)
        unless remaining
          @state = :unregistered
          @service_route = []
          @granted_at = nil
          return Result.new(@state, [failed])
        end

        # The grant itself is unchanged, so what is left of it rebuilds the timer
        # while the next refresh still asks for the granted lifetime.
        @state = :registered
        @granted_at = now.to_i - (@last_expires.to_i - remaining)
        Result.new(@state, [start_refresh_timer_action(remaining), failed])
      end

      def handle_success(response, now)
        now ||= Time.now

        case @state
        when :registering, :refreshing
          # RFC 3261 Section 10.2: the grant is the registrar's decision and applies
          # as granted, however short, so the refresh is scheduled inside it.
          expires = ResponseReader.expires_hint(
            response, @register_expires || @default_expires,
            :contact => @contact_uri, :sip_instance => @sip_instance, :reg_id => @reg_id
          )
          @last_short = expires.positive? && expires < MIN_EXPIRES
          if expires <= 0
            @state = :unregistered
            @auth_retries = 0
            @service_route = []
            @granted_at = nil
            @operation_expires = nil
            return Result.new(@state, [{ :type => :unregistered }])
          end

          @service_route = ResponseReader.service_route(response)
          @last_expires = expires
          @granted_at = now.to_i
          @auth_retries = 0
          @operation_expires = nil
          @recoverable = false
          @state = :registered
          actions = [start_refresh_timer_action(expires)]
          actions << outbound_negotiation_action(response)
          actions << registration_warning(expires) if @last_short

          if @refresh_queued
            @refresh_queued = false
            @state = :refreshing
            @operation_expires = @last_expires
            @recoverable = true
            actions << send_register_action(@last_expires)
          end

          Result.new(@state, actions)
        when :unregistering
          @state = :unregistered
          @auth_retries = 0
          @service_route = []
          @granted_at = nil
          @operation_expires = nil
          Result.new(@state, [{ :type => :unregistered }])
        else
          Result.new(@state, [])
        end
      end

      def handle_refusal(_code, now)
        previous = @state
        # RFC 3608 Section 6.1: a refused re-registration discards the stored
        # service route. 401 and 407 are challenges, handled above, not refusals.
        @service_route = []
        return Result.new(@state, []) unless %i[registering refreshing unregistering].include?(previous)

        settle(now, previous == :unregistering ? :unregister_failed : :registration_failed)
      end

      # Reports that the granted lifetime is below the client's preferred minimum.
      #
      # RFC 3261 Section 10.2: the registrar states the granted lifetime, so the
      # client can warn when the value is below what it asked for.
      #
      # @param expires [Integer] the lifetime the registrar granted
      # @return [Hash] registration_warning action
      def registration_warning(expires)
        {
          :type => :registration_warning,
          :message => "short_expiry",
          :original_expires => expires,
          :effective_expires => expires,
          :minimum_expires => MIN_EXPIRES
        }
      end

      def send_register_action(expires)
        @register_expires = expires
        @register_uri_id = nil
        current_cseq = @cseq
        @cseq += 1
        action = {
          :type => :send_register,
          :expires => expires,
          :cseq => current_cseq,
          :authorization => @authorization,
          :call_id => @call_id,
          :via_branch => next_via_branch,
          :contact_uri => @contact_uri,
          :contact_params => contact_params
        }
        action[:authorization_header] = @authorization_header if @authorization
        action
      end

      # RFC 3261 Section 10.2.2: the removal names the binding being removed, so
      # it carries the Contact parameters of the registration that created it.
      def send_unregister_action
        current_cseq = @cseq
        @cseq += 1
        action = {
          :type => :send_unregister,
          :expires => 0,
          :cseq => current_cseq,
          :authorization => @authorization,
          :call_id => @call_id,
          :via_branch => next_via_branch,
          :contact_uri => @contact_uri,
          :contact_params => contact_params
        }
        action[:authorization_header] = @authorization_header if @authorization
        action
      end

      # RFC 3261 Section 10.3: the lifetime that is left of the binding already in
      # effect, nil once the grant the registrar made has run out.
      def remaining_lifetime(now)
        return nil if @granted_at.nil?

        remaining = @last_expires.to_i - (now.to_i - @granted_at.to_i)
        remaining.positive? ? remaining : nil
      end

      # RFC 3261 Section 10.2: the refresh runs at half the granted lifetime. A grant
      # of less than a second still gets a sub-second interval, so the timer fires
      # before the binding lapses.
      def start_refresh_timer_action(expires)
        {
          :type => :start_timer,
          :timer => {
            :name => :refresh_timer,
            :interval_s => expires / 2.0
          }
        }
      end

      def next_via_branch
        "z9hG4bK#{SecureRandom.hex(8)}"
      end

      # RFC 5626 Section 4.1: a REGISTER Contact carries the instance-id and reg-id.
      # The "ob" parameter belongs on dialog-forming Contacts and on the Path value
      # an edge proxy inserts; it is not part of the REGISTER Contact.
      def contact_params
        {
          "+sip.instance" => "\"<#{@sip_instance}>\"",
          "reg-id" => @reg_id.to_s
        }
      end

      def outbound_negotiation_action(response)
        supported = ResponseReader.raw_headers(response, "supported").first
        required = ResponseReader.raw_headers(response, "require").first

        supports_outbound = token_present?(supported, "outbound") || token_present?(required, "outbound")
        @outbound_supported = supports_outbound

        if supports_outbound
          { :type => :outbound_negotiated, :mode => :outbound }
        else
          { :type => :outbound_fallback, :mode => :non_outbound }
        end
      end

      def token_present?(header, token)
        return false if header.nil?

        values = header.value.to_s.split(",").map { |v| v.to_s.strip.downcase }
        values.include?(token.to_s.downcase)
      end
    end
  end
end
