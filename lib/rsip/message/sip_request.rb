module RSIP
  module Message
    class SIPRequest

      ANI_HEADERS = ['p-charge-info', 'p-preferred-identity', 'p-asserted-identity', 'from']

      attr_accessor :data, :heading, :headers

      def initialize(data = nil, heading = {}, headers = [])
        @data = data
        @heading = (heading || {}).with_indifferent_access
        @headers = headers
        @headers_map = {}.with_indifferent_access
        init_headers_map
      end

      def init_headers_map
        if @headers

          @headers.each do |header|
            key = (header.format == 'compact') ? header.default_name.downcase.to_sym : header.key.downcase.to_sym

            if !@headers_map.has_key?(key)
              @headers_map[key] = [header]
            else
              @headers_map[key] << header
            end
          end

        end
      end

      def method
        @heading[:method]
      end

      def request_uri(reload = false)
        unless reload
          @request_uri = Parser.value_to_sip_uri @heading[:uri]
        else
          @request_uri
        end
      end

      def headers_by_key(key)
        k = key.is_a?(String) ? key.downcase : key
        @headers_map[k] || []
      end

      def sip_uris_by_key(key)
        uris = []

        self.headers_by_key(key).each do |h|
          uris += h.parsed_value.to_sip_uris
        end

        uris.compact!

        uris
      end

      def prefix(regexp = /^(.+\W{1})/)
        @prefix || self.request_uri.user.prefix(regexp)
      end

      def prefix=(prefix)
        @prefix = prefix
      end

      def dialcode(regexp = /([\s\-\+a-zA-Z0-9]*)$/)
        @dialcode || self.request_uri.user.dialcode(regexp)
      end

      def dialcode=(dialcode)
        @dialcode = dialcode
      end

      def user
        self.request_uri.user
      end

      def rn(regexp = nil)
        @rn || self.request_uri.rn(regexp)
      end

      def rn=(rn)
        @rn = rn
      end

      def npdi?
        self.request_uri.npdi?
      end

      def npdi
        @npdi || self.request_uri.npdi
      end

      def npdi=(npdi)
        @npdi = npdi
      end

      def call_id
        if header = self.headers_by_key('call-id')[0]
          header.parsed_value.object
        end
      end

      def ani(regexp = /(.*)/)
        return @ani if @ani

        ANI_HEADERS.each do |k|
          self.headers_by_key(k).each do |header|
            uris = header.parsed_value.to_sip_uris
            uris.each do |uri|
              if uri && uri.user
                return uri.user.dialcode(regexp)
              end
            end
          end
        end

        nil
      end

      def ani=(ani)
        @ani = ani
      end

      def build_sip_response(status, additional_headers = [], options = {})
        base_headers = @headers_map.values_at(*SIPResponse::BASE_HEADER_KEYS)
        base_headers.flatten!.compact!
        headers = Header.order_by_line_number base_headers
        headers += additional_headers if additional_headers.is_a?(Array)

        SIPResponse.build('2.0', status, headers, options)
      end

    end
  end
end
