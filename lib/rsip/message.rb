module RSIP
  module Message
    extend self

    def parse(data)
      heading, headers, i = {}.with_indifferent_access, [], 0

      data.split("\r\n\r\n")[0].each_line("\r\n") do |line|
        next if line.blank?

        line.strip!

        if i == 0
          (heading[:request] = Parser.parse_request_line(line)) || (heading[:response] = Parser.parse_response_line(line))
        else
          header = Header.parse_line(line, 'line_number' => i)
          headers << header if header
        end

        i += 1
      end

      if heading[:request]
        SIPRequest.new data, heading[:request], headers
      elsif heading[:response]
        SIPResponse.new data, heading[:response], headers
      else
        raise SIPError.new 'Bad Message Type'
      end
    end

  end
end
