module RSIP
  module Message
    extend self

    def parse(data, options = {})
      options = (options || {}).with_indifferent_access
      raise SIPError.new('Bad Message Type') if data.nil? || data.empty?

      _ = {}.with_indifferent_access
      _ = []
      i = 0

      # §1: Collect all lines from header block (before CRLF-CRLF)
      header_lines = []
      first_line = nil

      header_block = data.split("\r\n\r\n")[0]
      raise SIPError.new('Bad Message Type') if header_block.nil?

      header_block.each_line("\r\n") do |line|
        next if line.blank?

        line.strip!

        if i == 0
          first_line = line
        else
          header_lines << { line: line, number: i }
        end

        i += 1
      end

      # §2: Extract heading (request or response) from first line
      heading = _extract_heading(first_line, options)

      # §3: Collect headers from remaining lines
      headers = _collect_headers(header_lines)

      # §4: Instantiate appropriate message type
      message = _instantiate_message(data, heading, headers)
      _validate_strict_message!(message, options)
      message
    end

    private

    # Extracts heading (request or response) from first line.
    # Preserves: I2 (Request vs Response Detection), I6 (Indifferent Access)
    # Input: first_line (String, non-blank, stripped)
    # Output: Hash with indifferent access containing either :request or :response key
    # RFC Ref: RFC 3261 Section 7.1 (Requests), 7.2 (Responses)
    # Raises: SIPError if neither request nor response format matches
    def _extract_heading(first_line, options = {})
      heading = {}.with_indifferent_access

      (heading[:request] = Parser.parse_request_line(first_line, options)) ||
        (heading[:response] = Parser.parse_response_line(first_line, options))

      heading
    end

    # Collects headers from remaining lines into Header objects.
    # Preserves: I4 (Header Collection), I5 (Lazy Parsing)
    # Input: header_lines (Array of hashes with :line and :number keys)
    # Output: Array of Header objects, maintaining order and filtering nils
    # RFC Ref: RFC 3261 Section 7.3 (Header Fields)
    # Side Effect: Line numbering preserved from original message
    def _collect_headers(header_lines)
      headers = []

      header_lines.each do |entry|
        header = Header.parse_line(entry[:line], line_number: entry[:number])
        headers << header if header
      end

      headers
    end

    # Creates SIPRequest or SIPResponse instance based on heading.
    # Preserves: I3 (Type-Based Instantiation), I7 (Message Body Preservation)
    # Input: data (full message string), heading (Hash with request/response key), headers (Array)
    # Output: SIPRequest or SIPResponse instance
    # RFC Ref: RFC 3261 Section 7.1–7.2 (Message Types)
    # Raises: SIPError if heading contains neither request nor response
    def _instantiate_message(data, heading, headers)
      if heading[:request]
        SIPRequest.new data, heading[:request], headers
      elsif heading[:response]
        SIPResponse.new data, heading[:response], headers
      else
        raise SIPError.new 'Bad Message Type'
      end
    end

    def _validate_strict_message!(message, options = {})
      return unless options[:strict]

      _validate_content_length!(message)
      _validate_cseq_for_request!(message)
    end

    def _validate_content_length!(message)
      content_length = _first_header_for(message, 'content-length')
      return unless content_length

      value = content_length.value.to_s.strip
      raise SIPError.new('Bad Message Type') unless value.match?(/^\d+$/)

      body = message.data.to_s.split("\r\n\r\n", 2)[1] || ''
      declared = value.to_i
      raise SIPError.new('Bad Message Type') unless declared == body.bytesize
    end

    def _validate_cseq_for_request!(message)
      return unless message.is_a?(SIPRequest)

      cseq = _first_header_for(message, 'cseq')
      return unless cseq

      parsed = cseq.parsed_value && cseq.parsed_value.object
      raise SIPError.new('Bad Message Type') unless parsed.is_a?(Hash)

      method = parsed['method']
      raise SIPError.new('Bad Message Type') if method.nil? || method != message.method
    end

    def _first_header_for(message, key)
      headers = message.headers_by_key(key)
      return nil if headers.nil? || headers.empty?

      headers.first
    end
  end
end
