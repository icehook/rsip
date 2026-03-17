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
        uri.attributes[:schema] = (options.has_key?(:schema) ? options[:schema] : schema).clone
        uri.attributes[:user] = options.has_key?(:user) ? user.regenerate(options[:user]) : user.regenerate
        uri.attributes[:password] = (options.has_key?(:password) ? options[:password] : password).clone
        uri.attributes[:host] = (options.has_key?(:host) ? options[:host] : host).clone
        uri.attributes[:port] = options.has_key?(:port) ? options[:port] : port
        uri.attributes[:params] = (options.has_key?(:params) ? options[:params] : params).clone
        uri.attributes[:headers] = (options.has_key?(:headers) ? options[:headers] : headers).clone
        uri.attributes[:params].merge!(options[:merge_params].clone) if options[:merge_params]
        if options[:blacklisted_params]
          uri.attributes[:params].delete_if do |k, _v|
            options[:blacklisted_params].include?(k)
          end
        end
        uri.build_full!

        uri
      end

      def build_full!
        a = ["#{schema}:", user.full, password, "@#{host}"]
        a << ":#{port}" if port
        p = params_string
        a << ";#{p}" unless p.blank?
        h = headers_string
        a << "?#{h}" unless h.blank?
        a.compact!
        @attributes[:full] = !a.blank? ? a.join : ''
      end

      def full
        @attributes[:full]
      end

      def parse_full!
        uri = Parser.parse_uri(full)
        @attributes = uri.attributes
      end

      def uri_encode
        full.gsub(%r{[^a-zA-Z0-9\-_.~:@/;=?&+,]}) { |c| '%%%02X' % c.ord }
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

      def params_string(_uri_encode = false)
        params.collect { |k, v| v == '' || v.nil? ? k : "#{k}=#{v}" }.join(';')
      end

      def headers
        @attributes[:headers] || {}
      end

      def headers_string(_uri_encode = false)
        headers.collect { |k, v| "#{k}=#{v}" }.join('&')
      end

      def host_as_fqdn
        RSIP.ip_to_fqdn host
      end

      def host_as_ip
        RSIP.fqdn_to_ip host
      end

      def rn(regexp = nil)
        rn = params[:rn] || (user ? user.rn : nil)

        if rn && regexp
          m = rn.match(regexp) if rn

          m[1] if m
        else
          rn
        end
      end

      def npdi?
        (%w[yes true] << nil).include?(npdi)
      end

      def npdi
        if params.has_key?(:npdi)
          params[:npdi]
        elsif user.params.has_key?(:npdi)
          user.params[:npdi]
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

        def build_full!
          a = [user]
          p = params_string
          a << p unless p.blank?
          @attributes[:full] = !a.blank? ? a.join(';') : ''
        end

        def full
          @attributes[:full]
        end

        def user
          @attributes[:user] || ''
        end

        def user_string(_uri_encode = false)
          user || ''
        end

        def params
          @attributes[:params] || {}
        end

        def params_string(_uri_encode = false)
          params.collect { |k, v| v == '' || v.nil? ? k : "#{k}=#{v}" }.join(';')
        end

        def prefix(regexp = /^(.+\W{1})/)
          m = user.match regexp

          m[1] if m
        end

        def dialcode(regexp = /([\s\-+a-zA-Z0-9]*)$/)
          m = user.match regexp

          m[1] if m
        end

        def rn(regexp = nil)
          rn = params[:rn]

          if rn && regexp
            m = rn.match(regexp)

            m[1] if m
          else
            rn
          end
        end

        def npdi?
          (%w[yes true] << nil).include?(npdi)
        end

        def npdi
          if !params.has_key?(:npdi)
            false
          else
            params[:npdi]
          end
        end
      end
    end
  end
end
