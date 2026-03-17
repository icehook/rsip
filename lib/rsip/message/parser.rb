module RSIP
  module Message
    module Parser
      include Header
      extend self

      MARK = ['-', '_', '.', '!', '~', '*', '\'', '(', ')']
      UNRESERVED = [*('a'..'z'),*('A'..'Z'),*(0..9)]
      RESERVED = [';', '/', '?', ':', '@', '&', '=', '+', '$', ',']
      USER_UNRESERVED = ['&', '=', '+', '$', ',', ';', '?', '/']
      URI_FROM_AOR_REGEXP = /((?:[\w\-.!%*_+`'~]+)(?:\s+[\w\-.!%*_+`'~]+)*|"[^"\\]*(?:\\.[^"\\]*)*")?\s*\<\s*([^>]*)\s*\>|((?:[^\s@"<]@)?[^\s]+)/
      URI_REGEXP = /^(tel|sips?):(?:([^\s>:@]+)(?::([^\s@>]+))?@*)?([\w\-\.]*)(?::(\d+))?((?:;[^\s=\?>;]+(?:=[^\s?\;]+)?)*)(\?([^\s&=>]+=[^\s&=>]+)(&[^\s&=>]+=[^\s&=>]+)*)?$/
      PARAMS_REGEXP = /\s*;\s*([\w\-.!%*_+`'~]+)(?:\s*=\s*([\w\-.!%*_+`'~]+|"[^"\\]*(\\.[^"\\]*)*"))?/
      USER_REGEXP = /^([\&\=\+\$\,\;\?\/]*[^\&\=\+\$\,\;\?\/]+)([\&\=\+\$\,\;\?\/a-zA-Z\d]*)/
      REQUEST_LINE_REGEXP = /^([\w\-.!%*_+`'~]+)\s([^\s]+)\sSIP\s*\/\s*(\d+\.\d+)/
      RESPONSE_LINE_REGEXP = /^SIP\/(\d+\.\d+)\s+(\d+)\s*(.*)\s*$/

      def mark
        MARK
      end

      def unreserved
        UNRESERVED + self.mark
      end

      def reserved
        RESERVED
      end

      def user_unreserved
        USER_UNRESERVED
      end

      def parse_request_line(data)
        m = data.match REQUEST_LINE_REGEXP if data

        if m
          {:method => m[1], :uri => parse_uri(m[2]), :version => m[3]}.with_indifferent_access
        end
      end

      def parse_response_line(data)
        m = data.match RESPONSE_LINE_REGEXP if data

        if m
          {:version => m[1], :status => m[2], :reason => m[3]}.with_indifferent_access
        end
      end

      def parse_uri_from_address_of_record(data)
        data.encode!('UTF-8', :invalid => :replace, :undef => :replace)
        m = data.match URI_FROM_AOR_REGEXP if data

        (m[2] || m[3]) if m
      end

      def parse_address_of_record(data)
        s = parse_uri_from_address_of_record data

        parse_uri s if s
      end

      def parse_params(data, params = {})
        a = data.split(PARAMS_REGEXP) if data
      end

      def parse_user(data)
        m = data.match USER_REGEXP if data

        if m
          SIPURI::SIPUser.new({ :full => data, :user => m[1], :params => (Hash[m[2].scan(/([^;=]+)(=([^;=]+))?/).map! {|a| [a[0],a[2]]}] if m[2] && !m[2].empty?) })
        end
      end

      def parse_uri(s = '')
        s.encode!('UTF-8', :invalid => :replace, :undef => :replace)
        s = URI.decode_www_form_component(s.gsub('+', '%2B'))
        s.encode!('UTF-8', 'binary', :invalid => :replace, :undef => :replace)

        m = s.match URI_REGEXP

        if m
           SIPURI.new({
                       :full => s,
                       :schema => m[1],
                       :user => self.parse_user(m[2]),
                       :password => m[3],
                       :host => m[4],
                       :port => m[5],
                       :params => (Hash[m[6].scan(/([^;=]+)(=([^;=]+))?/).map! {|a| [a[0],a[2]]}] if m[6] && !m[6].empty?),
                       :headers => (Hash[m[7].scan(/[^&=]+=[^&=]+/).map! {|a| a.split("=")}] if m[7] && !m[7].empty?)
                      })
        end
      end

      def explode_string(code)
        code.length.times.to_a.map! { |i| code[0,i+1] }
      end

      def value_to_sip_uri(value)
        if !value
          return nil
        elsif value.is_a?(SIPURI)
          return value
        elsif value.is_a?(Hash)
          return SIPURI.new(value)
        elsif value.is_a?(String)
          return parse_uri(value)
        else
          return nil
        end
      end

    end
  end
end
