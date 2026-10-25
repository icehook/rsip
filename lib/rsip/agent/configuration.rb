require "yaml"

module RSIP
  class Agent
    # Agent configuration object and block-based DSL.
    #
    # This class is a pure configuration container. It does not perform networking
    # or async I/O. It validates input eagerly and raises a single error listing all
    # validation issues.
    #
    # @example
    #   config = RSIP::Agent::Configuration.build do |c|
    #     c.sip do |sip|
    #       sip.aor = "sip:alice@example.com"
    #       sip.outbound_proxy = "sip:proxy.example.com:5060"
    #       sip.credentials = { "username" => "alice", "password" => "secret" }
    #     end
    #   end
    class Configuration
      VALID_PROTOCOLS = %i[udp tcp wss].freeze

      # Simple section object for DSL assignment.
      class Section
        def initialize(name, defaults = {})
          @name = name
          defaults.each { |k, v| instance_variable_set("@#{k}", v) }
        end

        def method_missing(name, *args, &block)
          method_name = name.to_s
          if method_name.end_with?("=")
            key = method_name[0...-1]
            if respond_to?(name)
              super
            else
              raise RSIP::SIPError, "Unknown config key: #{@name}.#{key}"
            end
          end

          super
        end

        def respond_to_missing?(name, include_private = false)
          super
        end
      end

      class SipSection < Section
        attr_accessor :aor, :outbound_proxy, :realm, :credentials
        attr_accessor :register_expires, :outbound, :instance_id

        def initialize
          super(:sip, {
            :register_expires => 3600,
            :outbound => false,
            :instance_id => nil,
            :realm => nil,
            :credentials => {}
          })
        end
      end

      class TransportSection < Section
        attr_accessor :protocols, :bind_host, :bind_port
        attr_accessor :wss_url, :keep_alive, :dns_cache_ttl

        def initialize
          super(:transport, {
            :protocols => %i[udp tcp],
            :bind_host => "0.0.0.0",
            :bind_port => 5060,
            :wss_url => nil,
            :keep_alive => 25,
            :dns_cache_ttl => 60
          })
        end
      end

      class LoggingSection < Section
        attr_accessor :level, :output, :sip_trace

        def initialize
          super(:logging, {
            :level => :info,
            :output => :stdout,
            :sip_trace => false
          })
        end
      end

      class IdentitySection < Section
        attr_accessor :allowed_private_hosts, :open_timeout, :read_timeout
        attr_accessor :max_bytes, :cache_ttl, :revocation_policy

        # Override inspect to prevent internal network policy leakage in
        # debug output (allowed private hosts name internal infrastructure).
        def inspect
          "#<#{self.class}:#{format('0x%016x', object_id)} policy=#{revocation_policy}>"
        end

        DNS_LABEL = /\A(?:[A-Za-z0-9](?:[A-Za-z0-9-]{0,61}[A-Za-z0-9])?\.)*[A-Za-z0-9](?:[A-Za-z0-9-]{0,61}[A-Za-z0-9])?\z/
        REVOCATION_POLICIES = %i[hard_fail soft_fail disabled].freeze

        def initialize
          super(:identity, {
            :allowed_private_hosts => [],
            :open_timeout => 3,
            :read_timeout => 5,
            :max_bytes => 1_048_576,
            :cache_ttl => 300,
            :revocation_policy => :hard_fail
          })
        end

        def validate!
          errors = []

          hosts = @allowed_private_hosts
          unless hosts.is_a?(Array)
            errors << "identity.allowed_private_hosts must be an array"
            hosts = []
          end

          hosts.each do |host|
            unless host.is_a?(String) && host.match?(DNS_LABEL) && !ip_address?(host)
              errors << "identity.allowed_private_hosts contains invalid entry: #{host}" \
                        " (must be a DNS name, not a wildcard or IP address)"
            end
          end

          %i[open_timeout read_timeout max_bytes cache_ttl].each do |key|
            value = public_send(key)
            unless value.is_a?(Integer) && value.positive?
              errors << "identity.#{key} must be a positive integer"
            end
          end

          unless REVOCATION_POLICIES.include?(@revocation_policy.to_sym)
            errors << "identity.revocation_policy must be one of: #{REVOCATION_POLICIES.join(', ')}"
          end

          errors
        end

        private

        def ip_address?(host)
          return true if host =~ /\A\d{1,3}(?:\.\d{1,3}){3}\z/

          return true if host =~ /\A[0-9a-f:]+\z/ && host.include?(":")

          false
        end
      end

      attr_reader :sip, :transport, :logging, :identity

      def self.build(&block)
        new(&block)
      end

      def initialize
        @sip = SipSection.new
        @transport = TransportSection.new
        @logging = LoggingSection.new
        @identity = IdentitySection.new

        yield(self) if block_given?

        validate!
      end

      def sip
        return @sip unless block_given?

        yield(@sip)
      end

      def transport
        return @transport unless block_given?

        yield(@transport)
      end

      def logging
        return @logging unless block_given?

        yield(@logging)
      end

      def identity
        return @identity unless block_given?

        yield(@identity)
      end

      def validate!
        errors = []

        errors.concat(validate_sip)
        errors.concat(validate_transport)
        errors.concat(validate_logging)
        errors.concat(@identity.validate!)

        return true if errors.empty?

        raise RSIP::SIPError, "Invalid agent configuration: #{errors.join('; ')}"
      end

      private

      def validate_sip
        errors = []

        if @sip.aor.to_s.strip.empty?
          errors << "sip.aor is required"
        elsif !valid_sip_uri?(@sip.aor)
          errors << "sip.aor must be a valid sip/sips URI"
        end

        if @sip.outbound_proxy.to_s.strip.empty?
          errors << "sip.outbound_proxy is required"
        elsif !valid_sip_uri?(@sip.outbound_proxy)
          errors << "sip.outbound_proxy must be a valid sip/sips URI"
        end

        credentials = (@sip.credentials || {}).with_indifferent_access
        errors << "sip.credentials.username is required" if credentials[:username].to_s.strip.empty?
        errors << "sip.credentials.password is required" if credentials[:password].to_s.strip.empty?

        errors << "sip.register_expires must be a positive integer" if @sip.register_expires.to_i <= 0

        errors
      end

      def validate_transport
        errors = []

        protocols = Array(@transport.protocols).map { |p| p.to_sym }
        invalid = protocols.reject { |p| VALID_PROTOCOLS.include?(p) }
        errors << "transport.protocols contains unsupported values: #{invalid.join(', ')}" unless invalid.empty?

        port = @transport.bind_port.to_i
        errors << "transport.bind_port must be between 1 and 65535" if port < 1 || port > 65_535

        if protocols.include?(:wss)
          if @transport.wss_url.to_s.strip.empty?
            errors << "transport.wss_url is required when :wss protocol is enabled"
          elsif @transport.wss_url.to_s !~ /\Awss:\/\//i
            errors << "transport.wss_url must start with wss://"
          end
        end

        errors << "transport.keep_alive must be a positive integer" if @transport.keep_alive.to_i <= 0
        errors << "transport.dns_cache_ttl must be a positive integer" if @transport.dns_cache_ttl.to_i <= 0

        errors
      end

      def validate_logging
        errors = []
        levels = %i[debug info warn error fatal]
        errors << "logging.level must be one of: #{levels.join(', ')}" unless levels.include?(@logging.level.to_sym)

        outputs = %i[stdout stderr]
        errors << "logging.output must be one of: #{outputs.join(', ')}" unless outputs.include?(@logging.output.to_sym)

        errors
      end

      def valid_sip_uri?(value)
        return false if value.to_s.strip.empty?

        uri = RSIP::Message::Parser.value_to_sip_uri(value)
        !uri.nil?
      rescue StandardError
        false
      end
    end

    module ConfigurationInspect
      # Override inspect to prevent credential leakage in debug output
      def inspect
        "#<#{self.class}:#{format('0x%016x', object_id)}>"
      end
    end

    Configuration.prepend(ConfigurationInspect)

    class SipSection
      # Override inspect to prevent credential leakage in debug output
      def inspect
        "#<#{self.class}:#{format('0x%016x', object_id)} aor=...>"
      end
    end

    class << self
      # Build configuration from YAML file and optional override block.
      #
      # @param path [String] absolute or relative YAML file path
      # @yieldparam c [RSIP::Agent::Configuration] optional override block after YAML load
      # @return [RSIP::Agent::Configuration]
      # @raise [RSIP::SIPError] when file is missing, malformed, or invalid
      def from_config(path, &block)
        unless File.exist?(path)
          raise RSIP::SIPError, "Config file not found: #{path}"
        end

        data = YAML.safe_load(File.read(path), aliases: false)
        unless data.is_a?(Hash)
          raise RSIP::SIPError, "Invalid config: YAML root must be a mapping"
        end

        Configuration.build do |c|
          apply_hash_to_configuration(c, data)
          block.call(c) if block
        end
      rescue Psych::SyntaxError => e
        raise RSIP::SIPError, "Invalid config YAML: #{e.message}"
      rescue Psych::AliasesNotEnabled => e
        raise RSIP::SIPError, "Invalid config YAML: aliases not supported"
      end

      private

      def apply_hash_to_configuration(config, data)
        map_section(config.sip, data["sip"] || data[:sip], "sip")
        map_section(config.transport, data["transport"] || data[:transport], "transport")
        map_section(config.logging, data["logging"] || data[:logging], "logging")
        map_section(config.identity, data["identity"] || data[:identity], "identity")
      end

      def map_section(section_obj, attrs, section_name)
        return if attrs.nil?
        unless attrs.is_a?(Hash)
          raise RSIP::SIPError, "Invalid config: section #{section_name} must be a mapping"
        end

        attrs.each do |k, v|
          setter = "#{k}="
          begin
            section_obj.public_send(setter, v)
          rescue RSIP::SIPError
            raise
          rescue NoMethodError
            raise RSIP::SIPError, "Unknown config key: #{section_name}.#{k}"
          end
        end
      end
    end
  end
end
