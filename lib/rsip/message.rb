module RSIP
  module Message
    extend self

    def parse(data)
      heading, headers = {}.with_indifferent_access, []
      self.encode(data).partition("\r\n\r\n")[0].split("\r\n").each_with_index do |line, i|
        next if line.blank?

        if i == 0
          (heading['request'] = Parser.parse_request_line(line)) || (heading['response'] = Parser.parse_response_line(line))
        else
          header = Header.parse_line(line, 'line_number' => i)
          headers << header if header
        end
      end

      if heading['request']
        SIPRequest.new data, heading['request'], headers
      elsif heading['response']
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
