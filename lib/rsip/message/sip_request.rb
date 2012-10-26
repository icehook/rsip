module RSIP
  module Message
    class SIPRequest < Storable
      extend Message::Builder

      field :data => String
      field :heading => Hash
      field :headers => Array
      field :attributes => Hash

      def initialize(data = nil, heading = nil, headers = nil)
        @data = data
        @heading = heading
        @headers = headers
        init_headers_map
      end

      def init_headers_map
        if @headers

          @headers_map = HashWithIndifferentAccess.new
          @headers.each do |header|
            key = header.key.downcase

            if !@headers_map.has_key?(key)
              @headers_map[key] = [header]
            else
              @headers_map[key] << header
            end
          end

        end
      end

      def method
        @heading['method']
      end

      def request_uri
        Parser.value_to_sip_uri @heading['uri']
      end

      def headers(key)
        @headers_map[key] if @headers_map
      end

      def prefix(regexp = /^(.+\W{1})/)
        self.request_uri.user.prefix(regexp)
      end

      def dialcode(regexp = /([\s\-\+a-zA-Z0-9]*)$/)
        self.request_uri.user.dialcode(regexp)
      end

      def rn
        self.request_uri.rn
      end

      def npdi
        self.request_uri.npdi
      end

      def call_id
        self.headers('call-id')
      end

      def ani(regexp = /(.*)/)
        ['p-charge-info', 'p-preferred-identity', 'p-asserted-identity', 'from'].each do |k|
          header = self.headers(k)
          if header && header['parts'] && header['parts']['uri']
            uri = Message::Parser.value_to_sip_uri(header['parts']['uri'])
            if uri.user
              return uri.user.dialcode(regexp)
            end
          end
        end
      end

      def build_sip_response(status_code, options = Builder.default_sip_response_options)
        Builder.build_sip_response self, status_code, options
      end

    end
  end
end

