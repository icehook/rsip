module RSIP
  module Message
    module Builder

      class << self

        def base_sip_response_headers
          ['to', 'from', 'call-id', 'cseq', 'via', 'max-forwards']
        end

        def default_sip_response_options
          { 'include' => { 'additional_headers' => {} } }
        end

        def build_sip_response(sip_request, status_code, options = default_sip_response_options)
          if sip_request.attributes && status_code
            h = { }

            self.base_sip_response_headers.each do |k|
              h[k] = sip_request.headers(k) if sip_request.headers(k)
            end

            h.merge! options['include']['additional_headers']

            SIPResponse.build('version' => sip_request.attributes['version'],
                              'status' => status_code,
                              'reason' => RSIP.response_codes[status_code],
                              'headers' => h)
          end
        end

      end

      def build(attributes)

      end

      def build_headers(headers)
        a = []

        headers.each do |k,v|
          if v.is_a?(Array)
            v.each {|r| a << "#{r['name']}: #{r['full']}" }
          elsif v.is_a?(Hash) && v.has_key?('name') && v.has_key?('full')
            a << "#{v['name']}: #{v['full']}"
          end
        end

        a.join("\r\n")
      end

    end
  end
end