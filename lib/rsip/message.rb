module RSIP
  module Message
    extend self

    def parse(data)
      heading, headers = {}, []
      data.partition("\r\n\r\n")[0].split("\r\n").each_with_index do |line, i|
        if i == 0
          (heading['request'] = Parser.parse_request_line(line)) || (heading['response'] = self.parse_response_line(line))
        else
          headers << Header.parse_line(line, 'line_number' => i)
        end
      end

      if heading.has_key?('request')
        SIPRequest.new data, heading['request'], headers
      elsif heading.has_key?('response')
        SIPResponse.new data, heading['response'], headers
      else
        raise SIPError.new 'Bad Message Type'
      end
    end

    def encode(s)
      s.encode('UTF-8', :invalid => :replace)
    end

  end
end
