module RSIP
  module Message
    class SIPURI

      attr_accessor :attributes

      def initialize(attributes = {})
        @attributes = attributes.with_indifferent_access
      end

      def full
        @attributes[:full]
      end

      def parse_full!
        original = self.full
        s = Parser.parse_uri_from_address_of_record(original)
        uri = Parser.parse_uri(s)
        uri.attributes[:full] = original
        @attributes = uri.attributes
      end

      def schema
        @attributes[:schema]
      end

      def user
        if @attributes.has_key?(:user) && @attributes[:user].is_a?(SIPUser)
          @attributes[:user]
        elsif @attributes.has_key?(:user) && @attributes[:user].is_a?(Hash)
          SIPUser.from_hash @attributes[:user]
        end
      end

      def password
        @attributes[:password]
      end

      def host
        @attributes[:host]
      end

      def port
        @attributes[:port] && !@attributes[:port].empty? ? @attributes[:port].to_i : nil
      end

      def params
        @attributes[:params] || {}
      end

      def headers
        @attributes[:headers] || {}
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
        %w(yes true).include?(self.npdi)
      end

      def npdi
        self.params[:npdi] ||  self.user.npdi
      end

      class SIPUser

        attr_accessor :attributes

        def initialize(attributes = {})
          @attributes = attributes.with_indifferent_access
        end

        def full
          @attributes[:full]
        end

        def user
          @attributes[:user]
        end

        def params
          @attributes[:params] || {}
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
          self.npdi && self.npdi != 'no'
        end

        def npdi
          self.params[:npdi] if self.params.has_key?(:npdi)
        end

      end

    end
  end
end