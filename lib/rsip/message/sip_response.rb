module RSIP
  module Message
    class SIPResponse

      BASE_HEADER_KEYS = ['to', 'from', 'call-id', 'cseq', 'via', 'max-forwards']

      attr_accessor :data, :heading, :headers

      def initialize(data = nil, heading = {}, headers = [])
        @data = data
        @heading = (heading || {}).with_indifferent_access
        @headers = headers
        @headers_map = {}.with_indifferent_access
        init_headers_map
      end

      def init_headers_map
        @headers_map = {}.with_indifferent_access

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

      def version
        @heading[:version]
      end

      def status
        self.status_code
      end

      def status_code
        @heading[:status].to_i if @heading[:status]
      end

      def reason
        @heading[:reason]
      end

      def headers_by_key(key)
        k = key.is_a?(String) ? key.downcase : key
        @headers_map && @headers_map.has_key?(k) ? @headers_map[k] : []
      end

      def self.build(version, status, headers = [], options = {})
        heading = { :version => version, :status => status, :reason => (options[:reason] || RSIP.response_codes[status.to_i]) }

        top = "SIP/#{heading[:version]} #{heading[:status]} #{heading[:reason]}"

        lines = [top]

        headers.each do |header|
          lines << header.serialize if header
        end

        data = lines.join("\r\n") << "\r\n\r\n"

        new data, heading, headers
      end

    end
  end
end
