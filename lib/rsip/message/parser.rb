module RSIP
  module Message
    module Parser
      include Header
      extend self

      MARK = ['-', '_', '.', '!', '~', '*', '\'', '(', ')']
      UNRESERVED = [*('a'..'z'), *('A'..'Z'), *(0..9)]
      RESERVED = [';', '/', '?', ':', '@', '&', '=', '+', '$', ',']
      USER_UNRESERVED = ['&', '=', '+', '$', ',', ';', '?', '/']
      URI_FROM_AOR_REGEXP = /((?:[\w\-.!%*_+`'~]+)(?:\s+[\w\-.!%*_+`'~]+)*|"[^"\\]*(?:\\.[^"\\]*)*")?\s*<\s*([^>]*)\s*>|((?:[^\s@"<]@)?[^\s]+)/
      URI_REGEXP = /^(tel|sips?):(?:([^\s>:@]+)(?::([^\s@>]+))?@*)?([\w\-.]*)(?::(\d+))?((?:;[^\s=?>;]+(?:=[^\s?;]+)?)*)(\?([^\s&=>]+=[^\s&=>]+)(&[^\s&=>]+=[^\s&=>]+)*)?$/
      PARAMS_REGEXP = /\s*;\s*([\w\-.!%*_+`'~]+)(?:\s*=\s*([\w\-.!%*_+`'~]+|"[^"\\]*(\\.[^"\\]*)*"))?/
      USER_REGEXP = %r{^([&=+$,;?/]*[^&=+$,;?/]+)([&=+$,;?/a-zA-Z\d]*)}
      REQUEST_LINE_REGEXP = %r{^([\w\-.!%*_+`'~]+)\s([^\s]+)\sSIP\s*/\s*(\d+\.\d+)}
      RESPONSE_LINE_REGEXP = %r{^SIP/(\d+\.\d+)\s+(\d+)\s*(.*)\s*$}
      STRICT_REQUEST_METHODS = %w(INVITE ACK BYE CANCEL REGISTER OPTIONS PRACK NOTIFY MESSAGE SUBSCRIBE REFER UPDATE INFO PUBLISH).freeze
      STRICT_URI_TRANSPORTS = %w(udp tcp sctp tls).freeze

      def mark
        MARK
      end

      def unreserved
        UNRESERVED + mark
      end

      def reserved
        RESERVED
      end

      def user_unreserved
        USER_UNRESERVED
      end

      def parse_request_line(data, options = {})
        options = (options || {}).with_indifferent_access
        m = data.match REQUEST_LINE_REGEXP if data

        return unless m

        if options[:strict]
          return unless STRICT_REQUEST_METHODS.include?(m[1])
        end

        uri = parse_uri(m[2], options)
        if options[:strict]
          return unless uri
        end

        { method: m[1], uri: uri, version: m[3] }.with_indifferent_access
      end

      def parse_response_line(data, options = {})
        options = (options || {}).with_indifferent_access
        m = data.match RESPONSE_LINE_REGEXP if data

        return unless m

        if options[:strict]
          status = m[2].to_i
          return unless status >= 100 && status <= 699
        end

        { version: m[1], status: m[2], reason: m[3] }.with_indifferent_access
      end

      def parse_uri_from_address_of_record(data)
        return unless data

        normalized_data = data.to_s.encode('UTF-8', invalid: :replace, undef: :replace)
        m = normalized_data.match URI_FROM_AOR_REGEXP

        m[2] || m[3] if m
      end

      def parse_address_of_record(data)
        s = parse_uri_from_address_of_record data

        parse_uri s if s
      end

      def parse_params(data, _params = {})
        data.split(PARAMS_REGEXP) if data
      end

      def parse_user(data)
        m = data.match USER_REGEXP if data

        return unless m

        SIPURI::SIPUser.new({ full: data, user: m[1], params: (if m[2] && !m[2].empty?
                                                                 Hash[m[2].scan(/([^;=]+)(=([^;=]+))?/).map! do |a|
                                                                   [a[0], a[2]]
                                                                 end]
                                                               end) })
      end

      def parse_uri(s = '', options = {})
        options = (options || {}).with_indifferent_access
        normalized_uri = s.to_s.encode('UTF-8', invalid: :replace, undef: :replace)
        normalized_uri = URI.decode_www_form_component(normalized_uri.gsub('+', '%2B'))
        normalized_uri = normalized_uri.encode('UTF-8', 'binary', invalid: :replace, undef: :replace)

        m = normalized_uri.match URI_REGEXP

        return unless m

        params = (if m[6] && !m[6].empty?
                    Hash[m[6].scan(/([^;=]+)(=([^;=]+))?/).map! do |a|
                      [a[0], a[2]]
                    end]
                  end)

        if options[:strict] && params && params['transport']
          return unless STRICT_URI_TRANSPORTS.include?(params['transport'].downcase)
        end

        SIPURI.new({
                     full: normalized_uri,
                     schema: m[1],
                     user: parse_user(m[2]),
                     password: m[3],
                     host: m[4],
                     port: m[5],
                     params: params,
                     headers: (Hash[m[7].scan(/[^&=]+=[^&=]+/).map! { |a| a.split('=') }] if m[7] && !m[7].empty?)
                   })
      end

      def explode_string(code)
        code.length.times.to_a.map! { |i| code[0, i + 1] }
      end

      def value_to_sip_uri(value)
        if !value
          nil
        elsif value.is_a?(SIPURI)
          value
        elsif value.is_a?(Hash)
          SIPURI.new(value)
        elsif value.is_a?(String)
          parse_uri(value)
        end
      end
    end
  end
end
