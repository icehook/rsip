module RSIP
  module Message
    class SIPURI

      attr_accessor :attributes

      def initialize(attributes = {})
        @attributes = attributes.with_indifferent_access
      end

      def regenerate(options = {})
        options = options.with_indifferent_access

        uri = self.class.new
        uri.attributes[:schema] = (options.has_key?(:schema) ? options[:schema] : self.schema).clone
        uri.attributes[:user] = options.has_key?(:user) ? self.user.regenerate(options[:user]) : self.user.regenerate
        uri.attributes[:password] = (options.has_key?(:password) ? options[:password] : self.password).clone
        uri.attributes[:host] = (options.has_key?(:host) ? options[:host] : self.host).clone
        uri.attributes[:port] = options.has_key?(:port) ? options[:port] : self.port
        uri.attributes[:params] = (options.has_key?(:params) ? options[:params] : self.params).clone
        uri.attributes[:headers] = (options.has_key?(:headers) ? options[:headers] : self.headers).clone
        uri.attributes[:params].merge!(options[:merge_params].clone) if options[:merge_params]
        uri.attributes[:params].delete_if { |k,v| options[:blacklisted_params].include?(k) } if options[:blacklisted_params]
        uri.build_full!

        uri
      end

      def build_full!
        a = ["#{self.schema}:", self.user.full, self.password, "@#{self.host}"]
        a << ":#{self.port}" if self.port
        p = self.params_string
        a << ";#{p}" unless p.blank?
        h = self.headers_string
        a << "?#{h}" unless h.blank?
        a.compact!
        @attributes[:full] = !a.blank? ? a.join : ''
      end

      def full
        @attributes[:full]
      end

      def parse_full!
        uri = Parser.parse_uri(self.full)
        @attributes = uri.attributes
      end

      def uri_encode
        URI.encode self.full
      end

      def schema
        @attributes[:schema] || ''
      end

      def user
        if @attributes.has_key?(:user) && @attributes[:user].is_a?(SIPUser)
          @attributes[:user]
        elsif @attributes.has_key?(:user) && @attributes[:user].is_a?(Hash)
          SIPUser.new @attributes[:user]
        end
      end

      def password
        @attributes[:password] || ''
      end

      def host
        @attributes[:host] || ''
      end

      def port
        @attributes[:port] && !@attributes[:port].empty? ? @attributes[:port].to_i : nil
      end

      def params
        @attributes[:params] || {}
      end

      def params_string(uri_encode = true)
        s = self.params.collect { |k,v| v == '' || v.nil? ? k : "#{k}=#{v}" }.join(";")
        uri_encode ? URI.encode(s) : s
      end

      def headers
        @attributes[:headers] || {}
      end

      def headers_string(uri_encode = true)
        s  = self.headers.collect { |k,v| "#{k}=#{v}" }.join("&")
        uri_encode ? URI.encode(s) : s
      end

      def host_as_fqdn
        RSIP.ip_to_fqdn self.host
      end

      def host_as_ip
        RSIP.fqdn_to_ip self.host
      end

      def rn(regexp = nil)
        rn = self.params[:rn] || (self.user ? self.user.rn : nil)

        if rn && regexp
          m = rn.match(regexp) if rn

          m[1] if m
        else
          rn
        end
      end

      def npdi?
        (%w(yes true) << nil).include?(self.npdi)
      end

      def npdi
        if self.params.has_key?(:npdi)
          self.params[:npdi]
        elsif self.user.params.has_key?(:npdi)
          self.user.params[:npdi]
        else
          false
        end
      end

      class SIPUser

        attr_accessor :attributes

        def initialize(attributes = {})
          @attributes = attributes.with_indifferent_access
        end

        def regenerate(options = {})
          options = options.with_indifferent_access

          sip_user = self.class.new
          sip_user.attributes[:user] = (options.has_key?(:user) ? options[:user] : self.user).clone
          sip_user.attributes[:params] = (options.has_key?(:params) ? options[:params] : self.params).clone
          sip_user.attributes[:params].merge!(options[:merge_params].clone) if options[:merge_params]
          sip_user.attributes[:params].delete_if { |k,v| options[:blacklisted_params].include?(k) } if options[:blacklisted_params]
          sip_user.build_full!

          sip_user
        end

        def build_full!
          a = [self.user]
          p = self.params_string
          a << p unless p.blank?
          @attributes[:full] = !a.blank? ? a.join(';') : ''
        end

        def full
          @attributes[:full]
        end

        def user
          @attributes[:user] || ''
        end

        def user_string(uri_encode = true)
          s = self.user || ''
          uri_encode ? URI.encode(s) : s
        end

        def params
          @attributes[:params] || {}
        end

        def params_string(uri_encode = true)
          s = self.params.collect { |k,v| v == '' || v.nil? ? k : "#{k}=#{v}" }.join(";")
          uri_encode ? URI.encode(s) : s
        end

        def prefix(regexp = /^(.+\W{1})/)
          m = self.user.match regexp

          m[1] if m
        end

        def dialcode(regexp = /([\s\-\+a-zA-Z0-9]*)$/)
          m = self.user.match regexp

          m[1] if m
        end

        def rn(regexp = nil)
          rn = self.params[:rn]

          if rn && regexp
            m = rn.match(regexp)

            m[1] if m
          else
            rn
          end
        end

        def npdi?
          (%w(yes true) << nil).include?(self.npdi)
        end

        def npdi
          if !self.params.has_key?(:npdi)
            false
          else
            self.params[:npdi]
          end
        end

      end

    end
  end
end