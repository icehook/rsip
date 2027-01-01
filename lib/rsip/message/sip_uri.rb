module RSIP
  module Message
    # Represents a parsed SIP or tel URI (RFC 3261 Section 19.1, RFC 3966).
    #
    # Stores all URI components (schema, user, password, host, port, params,
    # headers) in an attribute hash and exposes them via accessor methods.
    # The {#regenerate} method creates modified copies without mutating the receiver.
    #
    # @example Parse a SIP URI
    #   uri = RSIP::Message::Parser.parse_uri("sip:+15551234567;rn=15555550000@example.com")
    #   uri.user.user   # => "+15551234567"
    #   uri.host        # => "example.com"
    #   uri.rn          # => "15555550000"
    class SIPURI
      # URI parameters that affect equality comparison per RFC 3261 Section 19.1.4.
      COMPARISON_URI_PARAMS = %w[transport user ttl method maddr].freeze
      # NPDI values that are treated as truthy (nil means parameter present without a value).
      NPDI_TRUTHY_VALUES = [nil, "yes", "true"].freeze

      # @return [HashWithIndifferentAccess] all URI attribute values
      attr_accessor :attributes

      # @param attributes [Hash] URI component hash; keys: :schema, :user, :password,
      #   :host, :port, :params, :headers, :full, :wire
      def initialize(attributes = {})
        @attributes = attributes.with_indifferent_access
      end

      # Builds a Contact URI carrying GRUU-related registration parameters.
      #
      # RFC 5627 Section 4.1 defines the +sip.instance Contact parameter.
      # RFC 5627 Section 5 defines public and temporary GRUUs as Contact URI
      # parameters, and RFC 5626 Section 4.1 defines the reg-id Contact parameter
      # for outbound registrations.
      #
      # @param gruu_uri [String] SIP URI to parse for the Contact addr-spec
      # @param instance_id [String] AOR instance identifier (typically a URN UUID)
      # @param reg_id [Integer, String, nil] outbound registration identifier
      # @return [SIPURI, nil] parsed URI with +sip.instance and optional reg-id params
      # @see RSIP::Message::Parser.parse_uri
      def self.gruu_contact(gruu_uri, instance_id:, reg_id: nil)
        uri = Parser.parse_uri(gruu_uri)
        return unless uri

        uri.params["+sip.instance"] = instance_id.to_s =~ /\A<.*>\z/ ? instance_id.to_s : "<#{instance_id}>"
        uri.params["reg-id"] = reg_id.to_s unless reg_id.nil?
        uri.build_full!

        uri
      end

      # Returns a new {SIPURI} with attributes replaced by +options+.
      # Does not mutate the receiver. Supports merging or blacklisting params.
      #
      # @param options [Hash] attribute overrides and modifiers
      # @option options [String] :schema replace the URI schema
      # @option options [String, Hash] :user replace the user part
      # @option options [String] :password replace the password
      # @option options [String] :host replace the host
      # @option options [Integer, nil] :port replace the port
      # @option options [Hash] :params replace URI parameters
      # @option options [Hash] :headers replace URI headers
      # @option options [Hash] :merge_params hash to merge into params
      # @option options [Array<String>] :blacklisted_params parameter keys to remove
      # @return [SIPURI] new URI instance with applied options
      def regenerate(options = {})
        options = options.with_indifferent_access

        uri = self.class.new
        uri.attributes[:schema] = options.has_key?(:schema) ? options[:schema].clone : schema.clone
        if options.has_key?(:user)
          uri.attributes[:user] = user ? user.regenerate(options[:user]) : options[:user]
        else
          uri.attributes[:user] = user ? user.regenerate : nil
        end
        uri.attributes[:password] = options.has_key?(:password) ? options[:password].clone : password.clone
        uri.attributes[:host] = options.has_key?(:host) ? options[:host].clone : host.clone
        uri.attributes[:port] = options.has_key?(:port) ? options[:port] : port
        new_params = options.has_key?(:params) ? options[:params].clone : params.clone
        new_params.merge!(options[:merge_params].clone) if options[:merge_params]
        if options[:blacklisted_params]
          new_params.delete_if { |k, _v| options[:blacklisted_params].include?(k) }
        end
        uri.attributes[:params] = new_params
        uri.attributes[:headers] = options.has_key?(:headers) ? options[:headers].clone : headers.clone
        uri.build_full!

        uri
      end

      # Reconstructs the full URI string from component attributes and stores it in `:full`.
      # Called automatically by {#regenerate}. May also be called after manually editing attributes.
      # @return [void]
      def build_full!
        if user
          a = ["#{schema}:", user.full, password, "@#{host}"]
        else
          a = ["#{schema}:", host]
        end
        a << ":#{port}" if port
        p = params_string
        a << ";#{p}" unless p.blank?
        h = headers_string
        a << "?#{h}" unless h.blank?
        a.compact!
        @attributes[:full] = !a.blank? ? a.join : ""
        @attributes.delete(:wire)
      end

      # Returns the URI spelling to place on the wire.
      #
      # For a URI parsed from raw text this is the text exactly as received, with its
      # original percent escapes intact, so re-serializing never reinterprets an
      # escaped delimiter (RFC 3261 Section 19.1.2). Parsing and {#regenerate} replace
      # it with {#full}, and a manually constructed URI has none, so those return
      # {#full}.
      #
      # @return [String, nil] original escaped URI text, or {#full} for a built URI
      def wire_uri
        @attributes[:wire] || full
      end

      # Returns the full URI string as originally parsed or rebuilt by {#build_full!}.
      # @return [String, nil]
      def full
        @attributes[:full]
      end

      # Re-parses the current {#full} string, replacing all attributes in place.
      # Raises {RSIP::SIPParserError} when {#full} is blank or cannot be parsed.
      # @return [void]
      def parse_full!
        f = full
        if f.blank?
          raise RSIP::SIPParserError, "SIPURI#parse_full! called with blank full URI"
        end

        uri = Parser.parse_uri(f)
        unless uri && uri.respond_to?(:attributes)
          raise RSIP::SIPParserError, "SIPURI#parse_full! could not parse full URI: #{f.inspect}"
        end

        @attributes = uri.attributes
      end

      # Returns the full URI string with all non-URI-safe characters percent-encoded.
      # RFC 3261 Section 19.1.2: URI character escaping.
      # @return [String]
      def uri_encode
        URI::DEFAULT_PARSER.escape(full)
      end

      # Returns the URI schema (e.g., "sip", "sips", "tel").
      # @return [String]
      def schema
        @attributes[:schema] || ""
      end

      # Returns the {SIPUser} object for the user part, or nil when absent.
      # Normalizes a Hash attribute to a {SIPUser} instance in-place on first access.
      # @return [SIPUser, nil]
      def user
        u = @attributes[:user]
        return u if u.is_a?(SIPUser)
        return unless u.is_a?(Hash)

        @attributes[:user] = SIPUser.new(u)
      end

      # Returns the URI password component, or empty string when absent.
      # @return [String]
      def password
        @attributes[:password] || ""
      end

      # Returns the URI host component, or empty string when absent.
      # @return [String]
      def host
        @attributes[:host] || ""
      end

      # Returns the URI port as an Integer, or nil when not set.
      # @return [Integer, nil]
      def port
        @attributes[:port] && !@attributes[:port].empty? ? @attributes[:port].to_i : nil
      end

      # Returns the URI parameter hash (key => value or key => nil for valueless params).
      # @return [Hash]
      def params
        p = @attributes[:params]
        return @attributes[:params] = {}.with_indifferent_access unless p
        return p if p.is_a?(HashWithIndifferentAccess)

        @attributes[:params] = p.with_indifferent_access
      end

      # Returns URI parameters serialized as a semicolon-separated string.
      # RFC 3261 Section 19.1.2: URI character escaping.
      # @param uri_encode [Boolean] percent-encode output (default true); pass false for raw output
      # @example Raw parameters
      #   uri.params_string(false)
      # @return [String]
      def params_string(uri_encode = true)
        s = params.collect { |k, v| v == "" || v.nil? ? k : "#{k}=#{v}" }.join(";")
        uri_encode ? URI::DEFAULT_PARSER.escape(s) : s
      end

      # Returns the URI header hash (key => value).
      # @return [Hash]
      def headers
        @attributes[:headers] || {}
      end

      # Returns URI headers serialized as an ampersand-separated string.
      # RFC 3261 Section 19.1.2: URI character escaping.
      # @param uri_encode [Boolean] percent-encode output (default true); pass false for raw output
      # @example Raw headers
      #   uri.headers_string(false)
      # @return [String]
      def headers_string(uri_encode = true)
        s = headers.collect { |k, v| "#{k}=#{v}" }.join("&")
        uri_encode ? URI::DEFAULT_PARSER.escape(s) : s
      end

      # Performs a reverse DNS lookup for the host and returns the FQDN.
      # @return [String]
      def host_as_fqdn
        RSIP.ip_to_fqdn host
      end

      # Resolves the host to an IP address string.
      # @return [String]
      def host_as_ip
        RSIP.fqdn_to_ip host
      end

      # Returns the routing number (RN) from URI params or user params.
      # Optionally applies a regexp to extract a portion of the value.
      #
      # @param regexp [Regexp, nil] optional pattern to extract from the RN string
      # @return [String, nil]
      def rn(regexp = nil)
        rn = params[:rn] || (user ? user.rn : nil)

        if rn && regexp
          m = rn.match(regexp) if rn

          m[1] if m
        else
          rn
        end
      end

      # Returns the RFC 3841 feature tags carried in the URI parameters.
      # A feature tag is any parameter whose name begins with "+", such as
      # "+audio" or "+sip.instance". Names are returned with the "+" retained.
      #
      # @return [Array<Symbol>] feature tag names, empty when none are present
      def feature_tags
        params.keys.collect(&:to_s).select { |name| name.start_with?("+") }.collect(&:to_sym)
      end

      # Returns true when the URI carries the named RFC 3841 feature tag.
      # The name may be given with or without its leading "+".
      #
      # @param name [String, Symbol] feature tag name (e.g., :audio or "+audio")
      # @return [Boolean]
      def feature_tag?(name)
        wanted = name.to_s
        wanted = "+#{wanted}" unless wanted.start_with?("+")

        feature_tags.include?(wanted.to_sym)
      end

      # Returns true when NPDI is set and not explicitly "no" or "false".
      # Uses the {NPDI_TRUTHY_VALUES} frozen constant to avoid object allocation.
      # @return [Boolean]
      def npdi?
        NPDI_TRUTHY_VALUES.include?(npdi)
      end

      # Returns the NPDI parameter value from URI params or user params.
      # Returns false when the parameter is not present in either location.
      # @return [String, nil, false]
      def npdi
        if params.has_key?(:npdi)
          params[:npdi]
        elsif user.params.has_key?(:npdi)
          user.params[:npdi]
        else
          false
        end
      end

      # Returns true when the URI contains GRUU-identifying Contact parameters.
      #
      # RFC 5627 Section 5 defines "pub-gruu" and "temp-gruu" Contact parameters.
      # RFC 5627 Section 8.7 defines the "gr" URI parameter to indicate a GRUU.
      #
      # @return [Boolean] true when the URI has a GRUU-related parameter
      def gruu?
        params.has_key?("gr") || params.has_key?("pub-gruu") || params.has_key?("temp-gruu")
      end

      # Returns the public GRUU Contact parameter value.
      #
      # RFC 5627 Section 5.1 defines the "pub-gruu" Contact parameter.
      #
      # @return [String, nil] public GRUU URI parameter value
      def pub_gruu
        params["pub-gruu"]
      end

      # Returns the temporary GRUU Contact parameter value.
      #
      # RFC 5627 Section 5.2 defines the "temp-gruu" Contact parameter.
      #
      # @return [String, nil] temporary GRUU URI parameter value
      def temp_gruu
        params["temp-gruu"]
      end

      # Returns the +sip.instance Contact parameter value without angle brackets.
      #
      # RFC 5627 Section 4.1 defines the "+sip.instance" Contact parameter and
      # specifies it as a quoted string containing a URN enclosed in angle brackets.
      #
      # @return [String, nil] instance ID without surrounding angle brackets
      def sip_instance
        value = params["+sip.instance"]
        return unless value

        value.to_s.sub(/\A</, "").sub(/>\z/, "")
      end

      # Returns the outbound registration identifier from the "reg-id" param.
      #
      # RFC 5626 Section 4.1 defines the "reg-id" Contact parameter.
      #
      # @return [Integer, nil] registration identifier
      def reg_id
        value = params["reg-id"]
        value.nil? ? nil : value.to_i
      end

      # Returns the detected GRUU parameter type for the URI.
      #
      # RFC 5627 Section 5 defines "pub-gruu" and "temp-gruu" Contact
      # parameters. RFC 5627 Section 8.7 defines the "gr" URI parameter.
      #
      # @return [Symbol, nil] :pub, :temp, :gr, or nil
      def gruu_type
        if pub_gruu
          :pub
        elsif temp_gruu
          :temp
        elsif params.has_key?("gr")
          :gr
        end
      end

      # Returns a plain Ruby Hash representation of this URI.
      # All nested objects (user, params, headers) are converted to plain
      # Ruby types. Keys with empty or nil values are included as nil so the
      # shape is always consistent.
      #
      # @example
      #   uri = RSIP::Message::Parser.parse_uri("sip:alice@atlanta.com:5060;transport=udp")
      #   uri.to_h
      #   # => { "schema" => "sip", "user" => {"user"=>"alice",...}, "host" => "atlanta.com", ... }
      #
      # @return [Hash] plain hash with String keys:
      #   "schema", "user", "password", "host", "port", "params", "headers", "full"
      def to_h
        {
          "schema"   => schema.empty? ? nil : schema,
          "user"     => user ? user.to_h : nil,
          "password" => password.empty? ? nil : password,
          "host"     => host.empty? ? nil : host,
          "port"     => port,
          "params"   => params.to_h,
          "headers"  => headers.to_h,
          "full"     => full
        }
      end

      # Compares two SIP URIs for equality per RFC 3261 Section 19.1.4.
      # Scheme and host are compared case-insensitively; userinfo is compared
      # case-sensitively for SIP URIs. URI parameters "transport", "user",
      # "ttl", "method", and "maddr" must match (case-insensitive) if present
      # in both URIs; their one-sided presence makes URIs unequal. All other
      # URI parameters are ignored in the comparison. All URI headers must match.
      #
      # @param other [SIPURI] the URI to compare against
      # @return [Boolean]
      def ==(other)
        return false unless other.is_a?(SIPURI)
        self.class.equivalent?(self, other)
      end

      # Class-level URI comparison per RFC 3261 Section 19.1.4.
      # @param a [SIPURI] first URI
      # @param b [SIPURI] second URI
      # @return [Boolean]
      def self.equivalent?(a, b)
        return false unless a.is_a?(SIPURI) && b.is_a?(SIPURI)

        # 1. Scheme comparison (case-insensitive)
        return false unless a.schema.downcase == b.schema.downcase

        # 2. User part (case-sensitive for sip:, case-insensitive for tel:)
        a_user = a.user ? a.user.user.to_s : ""
        b_user = b.user ? b.user.user.to_s : ""
        if a.schema.downcase == "tel"
          return false unless a_user.downcase == b_user.downcase
        else
          return false unless a_user == b_user
        end

        # 3. Host (case-insensitive)
        return false unless a.host.downcase == b.host.downcase

        # 4. Port with SIP default application (sip: => 5060, sips: => 5061)
        default_port = case a.schema.downcase
                       when "sips" then 5061
                       else 5060
                       end
        a_port = a.port || default_port
        b_port = b.port || default_port
        return false unless a_port == b_port

        # 5. URI parameters: transport, user, ttl, method, maddr must match if both
        #    present; one-sided presence makes URIs unequal (RFC 3261 s.19.1.4)
        COMPARISON_URI_PARAMS.each do |param|
          a_has = a.params.has_key?(param)
          b_has = b.params.has_key?(param)
          if a_has != b_has
            return false
          elsif a_has
            return false unless a.params[param].to_s.downcase == b.params[param].to_s.downcase
          end
        end

        # 6. URI headers: all must match exactly
        return false unless (a.headers || {}) == (b.headers || {})

        true
      end

      # Represents the user part of a SIP URI, including optional parameters.
      #
      # Stores the raw user string and any semicolon-separated parameters
      # (e.g., `;rn=15555550000;npdi`). Used by {SIPURI} and the telecom
      # helpers on {SIPRequest}.
      class SIPUser
        # @return [HashWithIndifferentAccess] user attribute values (:user, :params, :full)
        attr_accessor :attributes

        # @param attributes [Hash] user component hash; keys: :user, :params, :full
        def initialize(attributes = {})
          @attributes = attributes.with_indifferent_access
        end

        # Returns a new {SIPUser} with attributes replaced by +options+.
        # Supports merging or blacklisting params.
        #
        # @param options [Hash] attribute overrides
        # @option options [String] :user replace the user string
        # @option options [Hash] :params replace user parameters
        # @option options [Hash] :merge_params merge into existing params
        # @option options [Array<String>] :blacklisted_params parameter keys to remove
        # @return [SIPUser] new instance
        def regenerate(options = {})
          options = options.with_indifferent_access

          sip_user = self.class.new
          sip_user.attributes[:user] = (options.has_key?(:user) ? options[:user] : user).clone
          sip_user.attributes[:params] = (options.has_key?(:params) ? options[:params] : params).clone
          sip_user.attributes[:params].merge!(options[:merge_params].clone) if options[:merge_params]
          if options[:blacklisted_params]
            sip_user.attributes[:params].delete_if do |k, _v|
              options[:blacklisted_params].include?(k)
            end
          end
          sip_user.build_full!

          sip_user
        end

        # Reconstructs the full user string from components and stores it in `:full`.
        # @return [void]
        def build_full!
          a = [user]
          p = params_string
          a << p unless p.blank?
          @attributes[:full] = !a.blank? ? a.join(";") : ""
        end

        # Returns the full user string including parameters.
        # @return [String, nil]
        def full
          @attributes[:full]
        end

        # Returns the raw user string without parameters.
        # @return [String]
        def user
          @attributes[:user] || ""
        end

        # Returns the user string, percent-encoded by default.
        # RFC 3261 Section 19.1.2: URI character escaping.
        # @param uri_encode [Boolean] percent-encode output (default true); pass false for raw output
        # @example Raw user string
        #   user.user_string(false)
        # @return [String]
        def user_string(uri_encode = true)
          s = user || ""
          uri_encode ? URI::DEFAULT_PARSER.escape(s) : s
        end

        # Returns the user parameter hash.
        # @return [Hash]
        def params
          p = @attributes[:params]
          return @attributes[:params] = {}.with_indifferent_access unless p
          return p if p.is_a?(HashWithIndifferentAccess)

          @attributes[:params] = p.with_indifferent_access
        end

        # Returns user parameters serialized as a semicolon-separated string.
        # RFC 3261 Section 19.1.2: URI character escaping.
        # @param uri_encode [Boolean] percent-encode output (default true); pass false for raw output
        # @example Raw user parameters
        #   user.params_string(false)
        # @return [String]
        def params_string(uri_encode = true)
          s = params.collect { |k, v| v == "" || v.nil? ? k : "#{k}=#{v}" }.join(";")
          uri_encode ? URI::DEFAULT_PARSER.escape(s) : s
        end

        # Returns the dialing prefix extracted from the user string.
        #
        # @param regexp [Regexp] pattern to match the prefix; first capture group is returned
        # @return [String, nil]
        def prefix(regexp = /^(.+\W{1})/)
          m = user.match regexp

          m[1] if m
        end

        # Returns the dial code extracted from the user string.
        #
        # @param regexp [Regexp] pattern to match the dial code; first capture group is returned
        # @return [String, nil]
        def dialcode(regexp = /([\s\-+a-zA-Z0-9]*)$/)
          m = user.match regexp

          m[1] if m
        end

        # Returns the routing number from user parameters.
        # Optionally applies a regexp to extract a portion of the value.
        #
        # @param regexp [Regexp, nil] optional pattern to apply to the RN value
        # @return [String, nil]
        def rn(regexp = nil)
          rn = params[:rn]

          if rn && regexp
            m = rn.match(regexp)

            m[1] if m
          else
            rn
          end
        end

        # Returns true when NPDI is set and not explicitly "no" or "false".
        # Uses {SIPURI::NPDI_TRUTHY_VALUES} frozen constant to avoid object allocation.
        # @return [Boolean]
        def npdi?
          SIPURI::NPDI_TRUTHY_VALUES.include?(npdi)
        end

        # Returns the NPDI parameter value from user params, or false when absent.
        # @return [String, nil, false]
        def npdi
          if !params.has_key?(:npdi)
            false
          else
            params[:npdi]
          end
        end

        # Returns a plain Ruby Hash representation of this user component.
        # All values are plain Ruby types (String, Hash, nil).
        #
        # @example
        #   user.to_h
        #   # => { "user" => "+15551234567", "params" => { "rn" => "15555550000" }, "full" => "+15551234567;rn=15555550000" }
        #
        # @return [Hash] plain hash with String keys: "user", "params", "full"
        def to_h
          {
            "user"   => user.empty? ? nil : user,
            "params" => params.to_h,
            "full"   => full
          }
        end
      end
    end
  end
end
