module RSIP
  module Message
    class SIPResponse < Storable

      BASE_HEADER_KEYS = ['to', 'from', 'call-id', 'cseq', 'via', 'max-forwards']

      field :data => String
      field :heading => Hash
      field :headers => Array
      field :attributes => Hash

      def initialize(data = nil, heading = {}, headers = [])
        @data = data
        @heading = heading
        @headers = headers
        init_headers_map
      end

      def init_headers_map
        if @headers

          @headers_map = HashWithIndifferentAccess.new
          @headers.each do |header|
            key = (header.format == 'compact') ? header.default_name.downcase : header.key.downcase
            header = header.parse

            if !@headers_map.has_key?(key)
              @headers_map[key] = [header]
            else
              @headers_map[key] << header
            end
          end

        end
      end

      def version
        @heading['version']
      end

      def status
        self.status_code
      end

      def status_code
        @heading['status_code'].to_i if @heading['status_code']
      end

      def reason
        @heading['reason']
      end

      def headers_by_key(key)
        key.downcase!
        @headers_map && @headers_map.has_key?(key) ? @headers_map[key] : []
      end

      def self.build(version, status_code, headers = [], options = {})
        heading = { 'version' => version, 'status_code' => status_code, 'reason' => (options['reason'] || RSIP.response_codes[status_code.to_i]) }

        top = "SIP/#{heading['version']} #{heading['status_code']} #{heading['reason']}"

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
