require "rsip/auth/digest_response"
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

        Result.new(@state, [])
      end

      # Returns a Hash of the client's full state with String keys,
      # suitable for JSON serialization and Redis storage.
      #
      # @return [Hash<String, Object>]
      def to_h
        {
          "version"          => 1,
          "state"            => @state.to_s,
          "default_expires"  => @default_expires,
          "max_auth_retries" => @max_auth_retries,
          "username"         => @username,
          "password"         => @password,
          "register_uri"     => @register_uri,
          "sip_instance"     => @sip_instance,
          "reg_id"           => @reg_id,
          "auth_retries"     => @auth_retries,
          "last_expires"     => @last_expires,
          "refresh_queued"   => @refresh_queued,
          "cseq"             => @cseq,
          "authorization"    => @authorization,
          "call_id"          => @call_id,
          "last_clamped"     => @last_clamped,
          "outbound_supported" => @outbound_supported
        }
      end

      # Reconstruct a Client from the Hash produced by {#to_h}.
      # @param h [Hash] the Hash returned by {#to_h}
      # @return [Client]
      def self.from_h(h)
        obj = new(
          :default_expires  => h["default_expires"],
          :max_auth_retries => h["max_auth_retries"],
          :username         => h["username"],
          :password         => h["password"],
          :register_uri     => h["register_uri"],
          :sip_instance     => h["sip_instance"],
          :reg_id           => h["reg_id"]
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

        challenge = extract_challenge(response)
        @authorization = build_authorization(challenge)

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
          expires = extract_expires(response)
          if expires == 0
            @state = :unregistered
            @auth_retries = 0
            return Result.new(@state, [{ :type => :unregistered }])
          end

          @last_expires = expires
          @auth_retries = 0
          @state = :registered
          actions = [start_refresh_timer_action(expires)]
          actions << outbound_negotiation_action(response)
          if @last_clamped
            actions << {
              :type => :registration_warning,
              :message => "expiry_clamped",
              :original_expires => response_expires_hint(response),
              :effective_expires => expires
            }
          end

          if @refresh_queued
            @refresh_queued = false
            @state = :refreshing
            actions << send_register_action(@last_expires)
          end

          Result.new(@state, actions)
        when :unregistering
          @state = :unregistered
          @auth_retries = 0
          Result.new(@state, [{ :type => :unregistered }])
        else
          Result.new(@state, [])
        end
      end

      def extract_challenge(response)
        www = read_headers_by_key(response, "www-authenticate")
        proxy = read_headers_by_key(response, "proxy-authenticate")
        header = www.first || proxy.first
        header ? header.value.to_s : ""
      end

      def extract_expires(response)
        contact_headers = read_headers_by_key(response, "contact")
        contact_headers.each do |header|
          m = header.value.to_s.match(/;\s*expires\s*=\s*(\d+)/i)
          return clamp_expires(m[1].to_i) if m
        end

        expires_headers = read_headers_by_key(response, "expires")
        if expires_headers.first
          return clamp_expires(expires_headers.first.value.to_i)
        end

        clamp_expires(@default_expires)
      end

      def clamp_expires(expires)
        @last_clamped = false
        return 0 if expires <= 0
        if expires < MIN_EXPIRES
          @last_clamped = true
          return MIN_EXPIRES
        end

        expires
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

      def read_headers_by_key(response, key)
        return [] unless response.respond_to?(:headers_by_key)

        method_obj = response.method(:headers_by_key)
        return response.headers_by_key(key) unless method_obj.arity == 0

        headers = response.headers_by_key
        return headers.call(key) if headers.respond_to?(:call)

        response.headers_by_key(key)
      rescue StandardError
        []
      end

      def build_authorization(challenge_value)
        return nil if challenge_value.to_s.strip.empty?
        return nil if @username.to_s.empty? || @password.to_s.empty?

        challenge = parse_digest_challenge(challenge_value)
        return nil if challenge["realm"].to_s.empty? || challenge["nonce"].to_s.empty?

        params = RSIP::Auth::DigestResponse.compute(
          :challenge => challenge,
          :username => @username,
          :password => @password,
          :method => REGISTER_METHOD,
          :uri => @register_uri
        )

        RSIP::Auth::DigestResponse.build_header(params)
      rescue StandardError
        nil
      end

      def parse_digest_challenge(challenge_value)
        raw = challenge_value.to_s.sub(/\ADigest\s+/i, "")
        parsed = {}

        raw.scan(/([A-Za-z][A-Za-z0-9_-]*)\s*=\s*(?:"([^"]*)"|([^,\s]+))/) do |k, quoted, token|
          parsed[k.downcase] = quoted || token
        end

        parsed
      end

      def response_expires_hint(response)
        expires_headers = read_headers_by_key(response, "expires")
        return expires_headers.first.value.to_i if expires_headers.first

        @last_expires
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
        supported = read_headers_by_key(response, "supported").first
        required = read_headers_by_key(response, "require").first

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
