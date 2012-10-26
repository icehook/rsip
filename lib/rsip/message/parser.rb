module RSIP
  module Message
    module Parser

      class << self

        def mark
          ['-', '_', '.', '!', '~', '*', '\'', '(', ')']
        end

        def unreserved
          [*('a'..'z'),*('A'..'Z'),*(0..9)] + self.mark
        end

        def reserved
          [';', '/', '?', ':', '@', '&', '=', '+', '$', ',']
        end

        def user_unreserved
          ['&', '=', '+', '$', ',', ';', '?', '/']
        end

        def parse_message(message)
          result, headers = {}, {}
          message.data.split("\r\n").each_with_index do |line, i|
            if i == 0
              (result['request'] = self.parse_request_line(line)) || (result['response'] = self.parse_response_line(line))
            else
              h = self.parse_header_line line
              case h && h['name'].downcase
                when 'to'
                  headers['to'] = {'name' => h['name'], 'full' => h['data'], 'parts' => self.parse_address_of_record(h['data'])}
                when 'from'
                  headers['from'] = {'name' => h['name'], 'full' => h['data'], 'parts' => self.parse_address_of_record(h['data'])}
                when 'contact'
                  headers['contact'] ||= []
                  headers['contact'] << {'name' => h['name'], 'full' => h['data'], 'parts' => h['data'].split(/\s*,\s*/).collect { |d| self.parse_address_of_record(d) }}
                when 'route'
                  headers['route'] ||= []
                  headers['route'] << {'name' => h['name'], 'full' => h['data'], 'parts' => h['data'].split(/\s*,\s*/).collect { |d| self.parse_address_of_record(d) }}
                when 'record-route'
                  headers['record-route'] ||= []
                  headers['record-route'] << {'name' => h['name'], 'full' => h['data'], 'parts' => h['data'].split(/\s*,\s*/).collect { |d| self.parse_address_of_record(d) }}
                when 'cseq'
                  headers['cseq'] = {'name' => h['name'], 'full' => h['data'], 'parts' => self.parse_cseq(h['data'])}
                when 'content-length'
                  headers['content-length'] = {'name' => h['name'], 'full' => h['data'].to_i}
                when 'refer-to'
                  headers['refer-to'] = {'name' => h['name'], 'full' => h['data'], 'parts' => self.parse_address_of_record(h['data'])}
                when 'via'
                  headers['via'] ||= []
                  headers['via'] << {'name' => h['name'], 'full' => h['data'], 'parts' => parse_via(h['data'])}
                when 'call-id'
                  headers['call-id'] = {'name' => h['name'], 'full' => h['data']}
                when 'www-authenticate'
                  # TODO
                when 'proxy-authenticate'
                  # TODO
                when 'authentication-info'
                  # TODO
                when 'authorization'
                  # TODO
                when 'proxy-authorization'
                  # TODO
                when 'p-asserted-identity'
                  headers['p-asserted-identity'] = {'name' => h['name'], 'full' => h['data'], 'parts' => self.parse_address_of_record(h['data'])}
                when 'p-charge-info'
                  headers['p-charge-info'] = {'name' => h['name'], 'full' => h['data'], 'parts' => self.parse_address_of_record(h['data'])}
                when 'p-preferred-identity'
                  headers['p-preferred-identity'] = {'name' => h['name'], 'full' => h['data'], 'parts' => self.parse_address_of_record(h['data'])}
                when 'max-forwards'
                  headers['max-forwards'] = {'name' => h['name'], 'full' => h['data'], 'parts' => { 'max_forwards' => (h['data'].to_i if h.has_key?('data')) }}
                when !nil?
                  k = h['name'].downcase
                  v = {'name' => h['name'], 'full' => h['data']}
                  if headers[k] && headers[k].is_a?(Array)
                    headers[k] << v
                  else
                    headers[k] = v
                  end
              end
            end
          end

          result['request']['headers'] = headers if result['request']
          result['response']['headers'] = headers if result['response']
          result
        end

        def parse_request_line(data)
          m = data.match /^([\w\-.!%*_+`'~]+)\s([^\s]+)\sSIP\s*\/\s*(\d+\.\d+)/ if data

          if m
            {'method' => m[1], 'uri' => parse_uri(m[2]), 'version' => m[3]}
          end
        end

        def parse_response_line(data)
          m = data.match /^SIP\/(\d+\.\d+)\s+(\d+)\s*(.*)\s*$/ if data

          if m
            {'version' => m[1], 'status' => m[2], 'reason' => m[3]}
          end
        end

        def parse_header_line(data)
          m = data.match /^([\S]*?)\s*:\s*([\s\S]*)$/ if data

          if m
            {'name' => m[1], 'data' => m[2]}
          end
        end

        def parse_address_of_record(data)
          m = data.match /((?:[\w\-.!%*_+`'~]+)(?:\s+[\w\-.!%*_+`'~]+)*|"[^"\\]*(?:\\.[^"\\]*)*")?\s*\<\s*([^>]*)\s*\>|((?:[^\s@"<]@)?[^\s;]+)/ if data

          if m
            {'name' => m[1], 'uri' => parse_uri(m[2] || m[3])}
          end
        end

        def parse_via(data)
          m = data.match /SIP\s*\/\s*(\d+\.\d+)\s*\/\s*([\S]+)\s+([^\s;:]+)(?:\s*:\s*(\d+))?/ if data

          if m
            {'version' => m[1], 'protocol' => m[2], 'host' => m[3], 'port' => (m[4].to_i unless m[4].nil? || m[4].empty?)}
          end
        end

        def parse_cseq(data)
          m = data.match /(\d+)\s*([\S]+)/ if data

          if m
            {'seq' => (m[1].to_i if m[1]), 'method' => m[2]}
          end
        end

        def parse_params(data, params = {})
          a = data.split(/\s*;\s*([\w\-.!%*_+`'~]+)(?:\s*=\s*([\w\-.!%*_+`'~]+|"[^"\\]*(\\.[^"\\]*)*"))?/) if data
        end

        def parse_user(data)
          m = data.match /^([\&\=\+\$\,\;\?\/]*[^\&\=\+\$\,\;\?\/]+)([\&\=\+\$\,\;\?\/a-zA-Z\d]*)/ if data

          if m
            SIPURI::SIPUser.new({ 'full' => data, 'user' => m[1], 'params' => (Hash[m[2].scan(/([^;=]+)(=([^;=]+))?/).collect {|a| [a[0],a[2]]}] if m[2] && !m[2].empty?) })
          end
        end

        def parse_uri(s = '')
          m = s.match /^(sips?):(?:([^\s>:@]+)(?::([^\s@>]+))?@)?([\w\-\.]+)(?::(\d+))?((?:;[^\s=\?>;]+(?:=[^\s?\;]+)?)*)(\?([^\s&=>]+=[^\s&=>]+)(&[^\s&=>]+=[^\s&=>]+)*)?$/

          if m
             SIPURI.new({
                         'full' => s,
                         'schema' => m[1],
                         'user' => self.parse_user(m[2]),
                         'password' => m[3],
                         'host' => m[4],
                         'port' => m[5],
                         'params' => (Hash[m[6].scan(/([^;=]+)(=([^;=]+))?/).collect {|a| [a[0],a[2]]}] if m[6] && !m[6].empty?),
                         'headers' => (Hash[m[7].scan(/[^&=]+=[^&=]+/).collect{|a| a.split("=")}] if m[7] && !m[7].empty?)
                        })
          end
        end

        def explode_string(code)
          code.length.times.to_a.collect {|i| code[0,i+1]}
        end

        def value_to_sip_uri(value)
          if value && value.is_a?(SIPURI)
            value
          elsif value && value.is_a?(Hash)
            SIPURI.from_hash value
          end
        end

      end

    end
  end
end
