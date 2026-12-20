require "rsip/registration/digest_handshake"
require "rsip/registration/response_reader"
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
    class Client
      Result = Struct.new(:state, :actions)

      DEFAULT_EXPIRES = 3600
      DEFAULT_MAX_AUTH_RETRIES = 3
      REGISTER_METHOD = "REGISTER"
      MIN_EXPIRES = 60

      attr_reader :state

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

      def initialize(options = {})
        options = (options || {}).with_indifferent_access
        @state = :unregistered
        @default_expires = options[:default_expires] || DEFAULT_EXPIRES
        @max_auth_retries = options[:max_auth_retries] || DEFAULT_MAX_AUTH_RETRIES
        @username = options[:username]
        @password = options[:password]
        @register_uri = options[:register_uri] || "sip:registrar.invalid"
        @sip_instance = options[:sip_instance] || "urn:uuid:#{SecureRandom.uuid}"
        @reg_id = options[:reg_id] || 1
        @auth_retries = 0
        @last_expires = @default_expires
        @refresh_queued = false
        @cseq = 1
        @authorization = nil
        @call_id = "reg-#{SecureRandom.hex(8)}@rsip"
        @last_clamped = false
        @outbound_supported = false
        @service_route = []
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

      def register(expires = nil)
        requested_expires = expires || @default_expires

        case @state
        when :unregistered
          @state = :registering
          Result.new(@state, [send_register_action(requested_expires)])
        when :registering
          @refresh_queued = true
          Result.new(@state, [])
        when :registered
          @state = :refreshing
          Result.new(@state, [send_register_action(requested_expires)])
        when :refreshing
          Result.new(@state, [])
        when :unregistering
          Result.new(@state, [])
        else
          Result.new(@state, [])
        end
      end

      def unregister
        return Result.new(@state, []) unless %i[registered refreshing].include?(@state)

        @state = :unregistering
        Result.new(@state, [send_unregister_action])
      end

      def timer_fired(name)
        return Result.new(@state, []) unless name == :refresh_timer
        return Result.new(@state, []) unless @state == :registered

        @state = :refreshing
        Result.new(@state, [send_register_action(@last_expires)])
      end

      def receive_response(response)
        code = response.status_code.to_i

        if code == 401 || code == 407
          return handle_auth_challenge(response)
        end

        return handle_success(response) if code >= 200 && code <= 299

        # RFC 3608 Section 6.1: a refused re-registration discards the stored
        # service route. 401 and 407 are challenges, handled above, not refusals.
        @service_route = [] if code >= 300

        Result.new(@state, [])
      end

      # Returns a Hash of the client's full state with String keys,
      # suitable for JSON serialization and Redis storage.
      #
      # @return [Hash<String, Object>]
      def to_h
        {
          "version" => 1,
          "state" => @state.to_s,
          "default_expires" => @default_expires,
          "max_auth_retries" => @max_auth_retries,
          "username" => @username,
          "password" => @password,
          "register_uri" => @register_uri,
          "sip_instance" => @sip_instance,
          "reg_id" => @reg_id,
          "auth_retries" => @auth_retries,
          "last_expires" => @last_expires,
          "refresh_queued" => @refresh_queued,
          "cseq" => @cseq,
          "authorization" => @authorization,
          "call_id" => @call_id,
          "last_clamped" => @last_clamped,
          "outbound_supported" => @outbound_supported,
          "service_route" => @service_route
        }
      end

      # Reconstruct a Client from the Hash produced by {#to_h}.
      # @param h [Hash] the Hash returned by {#to_h}
      # @return [Client]
      def self.from_h(h)
        obj = new(
          :default_expires => h["default_expires"],
          :max_auth_retries => h["max_auth_retries"],
          :username => h["username"],
          :password => h["password"],
          :register_uri => h["register_uri"],
          :sip_instance => h["sip_instance"],
          :reg_id => h["reg_id"]
        )
        # Restore state the constructor hardcodes or auto-generates.
        obj.instance_variable_set(:@state,            h["state"].to_sym)
        obj.instance_variable_set(:@auth_retries,     h["auth_retries"] || 0)
        obj.instance_variable_set(:@last_expires,     h["last_expires"] || h["default_expires"])
        obj.instance_variable_set(:@refresh_queued,   h["refresh_queued"] || false)
        obj.instance_variable_set(:@cseq,             h["cseq"] || 1)
        obj.instance_variable_set(:@authorization,    h["authorization"])
        obj.instance_variable_set(:@call_id,          h["call_id"])
        obj.instance_variable_set(:@last_clamped,     h["last_clamped"] || false)
        obj.instance_variable_set(:@outbound_supported, h["outbound_supported"] || false)
        obj.instance_variable_set(:@service_route, h["service_route"] || [])
        obj
      end

      private

      def handle_auth_challenge(response)
        return Result.new(@state, []) unless %i[registering refreshing].include?(@state)

        @auth_retries += 1
        if @auth_retries > @max_auth_retries
          @state = :unregistered
          return Result.new(@state, [{ :type => :registration_failed }])
        end

        challenge = ResponseReader.challenge(response)
        @authorization = DigestHandshake.authorization(
          challenge,
          :username => @username,
          :password => @password,
          :uri => @register_uri,
          :method => REGISTER_METHOD
        )

        send_action = send_register_action(@last_expires)
        send_action[:authorization] = @authorization if @authorization

        actions = [
          { :type => :registration_challenge, :challenge => challenge },
          send_action
        ]

        @state = :registering
        Result.new(@state, actions)
      end

      def handle_success(response)
        case @state
        when :registering, :refreshing
          hint = ResponseReader.expires(
            response, :default => @default_expires, :minimum => MIN_EXPIRES
          )
          @last_clamped = hint.clamped
          expires = hint.value
          if expires == 0
            @state = :unregistered
            @auth_retries = 0
            @service_route = []
            return Result.new(@state, [{ :type => :unregistered }])
          end

          @service_route = ResponseReader.service_route(response)
          @last_expires = expires
          @auth_retries = 0
          @state = :registered
          actions = [start_refresh_timer_action(expires)]
          actions << outbound_negotiation_action(response)
          actions << registration_warning(response, expires) if @last_clamped

          if @refresh_queued
            @refresh_queued = false
            @state = :refreshing
            actions << send_register_action(@last_expires)
          end

          Result.new(@state, actions)
        when :unregistering
          @state = :unregistered
          @auth_retries = 0
          @service_route = []
          Result.new(@state, [{ :type => :unregistered }])
        else
          Result.new(@state, [])
        end
      end

      # Reports that the granted lifetime was raised to the client's minimum.
      #
      # RFC 3261 Section 10.2: the registrar states the granted lifetime, so the
      # client can warn when the value is below what it asked for.
      #
      # @param response [Object] the 2xx response carrying the granted lifetime
      # @param expires [Integer] the effective lifetime after clamping
      # @return [Hash] registration_warning action
      def registration_warning(response, expires)
        {
          :type => :registration_warning,
          :message => "expiry_clamped",
          :original_expires => ResponseReader.expires_hint(response, @last_expires),
          :effective_expires => expires
        }
      end

      def send_register_action(expires)
        current_cseq = @cseq
        @cseq += 1
        {
          :type => :send_register,
          :expires => expires,
          :cseq => current_cseq,
          :authorization => @authorization,
          :call_id => @call_id,
          :via_branch => next_via_branch,
          :contact_params => contact_params
        }
      end

      def send_unregister_action
        current_cseq = @cseq
        @cseq += 1
        {
          :type => :send_unregister,
          :expires => 0,
          :cseq => current_cseq,
          :call_id => @call_id,
          :via_branch => next_via_branch
        }
      end

      def start_refresh_timer_action(expires)
        interval = [expires / 2, 1].max
        {
          :type => :start_timer,
          :timer => {
            :name => :refresh_timer,
            :interval_s => interval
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
