module RSIP
  # Entry point for parsing raw SIP message strings.
  #
  # Supports both SIP requests (RFC 3261 Section 7.1) and SIP responses
  # (RFC 3261 Section 7.2). All header values are parsed lazily on first access.
  #
  # @example Parse a SIP INVITE request
  #   msg = RSIP::Message.parse(raw_string)
  #   msg.method  # => "INVITE"
  #
  # @example Parse in strict mode
  #   msg = RSIP::Message.parse(raw_string, strict: true)
  module Message
    extend self

    autoload :ReasonHelper, "rsip/message/reason_helper"

    # RFC 3261 Section 7: Only SIP/2.0 is defined.
    # @return [String]
    REQUIRED_SIP_VERSION = "2.0".freeze

    # RFC 3261 Sections 8.1.1 and 20: mandatory headers for all SIP messages.
    # @return [Array<String>]
    REQUIRED_MESSAGE_HEADERS = %w[via to from call-id cseq].freeze

    # Matches a header continuation line (RFC 3261 Section 7.3.1: starts with SP or HTAB).
    # Frozen at load time; shared across all header-line iterations to avoid per-call allocation.
    # @return [Regexp]
    CONTINUATION_LINE_REGEXP = /\A[ \t]/.freeze

    # RFC 3261 Section 7: the empty line that ends the header section.
    # @return [String]
    HEADER_BODY_SEPARATOR = "\r\n\r\n".freeze

    # Matches the key portion of a Via header line for multi-hop splitting.
    # Frozen at load time; used by {._expand_via_hops} for every header line.
    # @return [Regexp]
    VIA_HEADER_PREFIX_REGEXP = /\A(Via|v)\s*:\s*/i.freeze

    # Matches the comma+SIP/ boundary used to split multi-hop Via headers
    # (RFC 3261 Section 7.3.1).
    # Frozen at load time; used by {._expand_via_hops} for every Via header.
    # @return [Regexp]
    VIA_HOP_SPLIT_REGEXP = /\s*,\s*(?=SIP\/)/.freeze

    # Parses a raw SIP message string into a {SIPRequest} or {SIPResponse}.
    #
    # In lenient mode (default), unrecognized methods, status codes, and
    # transports are accepted. In strict mode (`:strict => true`), they raise
    # {SIPError} or return nil.
    #
    # Header values are parsed **lazily**: each header's structured value is
    # computed only on the first call to {GenericHeader#parsed_value}. Use
    # {.deep_parse} to force all headers to be parsed immediately.
    #
    # @param data [String] raw SIP message string including headers and optional body
    # @param options [Hash] parsing options
    # @option options [Boolean] :strict (false) enable strict RFC 3261 validation
    # @option options [Boolean] :validate_grammar (false) enable RFC 3261 ABNF grammar checks
    # @return [SIPRequest, SIPResponse] parsed message object
    # @raise [SIPError] if the message is nil, empty, or cannot be classified as request or response
    # @see .lazy_parse
    # @see .deep_parse
    def parse(data, options = {})
      # Required once for the whole message: Reason headers reach this helper through
      # the header registry, and a load inside the per-line loop cost a constant lookup
      # on every header line.
      require "rsip/message/reason_helper"
      require "rsip/message/body_export"
      require "rsip/message/from_h"
      options = (options.nil? || options.empty?) ? Parser::EMPTY_OPTIONS : options.with_indifferent_access
      raise SIPError.new("Bad Message Type") if data.nil? || data.empty?

      # RFC 3261 s.7.1 requires CRLF; we accept bare LF for real-world compatibility.
      # Keep binary and CRLF-framed bodies intact (RFC 3261 Section 7.4.2).
      header_block, body = _split_header_block(data)

      # §1: Collect all lines from header block (before the empty line)
      header_lines = []
      first_line = nil
      i = 0

      header_block.each_line("\r\n") do |line|
        next if line.blank?

        line.rstrip!
        next if line.empty?

        if i == 0
          first_line = line.strip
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
      message = _instantiate_message(_compose_message_data(header_block, body), heading, headers)
      _validate_strict_message!(message, options)
      _validate_grammar!(message, options)
      message
    end

    # Explicitly lazy parse -- identical to {.parse} but signals to readers
    # that the caller intends to access few or no header values. Header values
    # remain unparsed until {GenericHeader#parsed_value} is called.
    # Use when you need only the first line (method, status code, URI) or
    # raw header strings and do not need structured header values.
    # RFC 3261 Section 7: message parsing entry points.
    # @param data [String] raw SIP message string
    # @param options [Hash] parsing options (same as {.parse})
    # @return [SIPRequest, SIPResponse]
    # @see .parse
    # @see .deep_parse
    def lazy_parse(data, options = {})
      parse(data, options)
    end

    # Deep parse -- parses the message and then immediately forces every header
    # value to be computed via {SIPRequest#force_parse!} or
    # {SIPResponse#force_parse!}. The returned message has no remaining lazy
    # work: all {GenericHeader#parsed_value} results and the request URI are
    # already materialized. Use when you will access most or all headers, or
    # when you need a fully-populated {SIPRequest#to_h} / {SIPResponse#to_h}
    # snapshot.
    # RFC 3261 Section 7: message parsing entry points.
    # @param data [String] raw SIP message string
    # @param options [Hash] parsing options (same as {.parse})
    # @return [SIPRequest, SIPResponse] message with all headers eagerly parsed
    # @see .parse
    # @see .lazy_parse
    # @see SIPRequest#force_parse!
    # @see SIPResponse#force_parse!
    def deep_parse(data, options = {})
      parse(data, options).force_parse!
    end

    # Reconstructs a message from a {SIPRequest#to_h} / {SIPResponse#to_h}
    # export; see {FromH.from_h} for the full contract.
    # RFC 3261 Section 7: message reconstruction mirrors the parse contract.
    # @param hash [Hash] to_h export with String keys
    # @return [SIPRequest, SIPResponse]
    # @raise [SIPError] if the export is missing required heading data
    def from_h(hash)
      FromH.from_h(hash)
    end

    private

    # Splits a raw message at the first empty line into its header section and body.
    # Recognizes both CRLF and bare LF before looking at any body bytes. A wholly
    # bare-LF text message keeps the legacy whole-message normalization; a message
    # that already uses CRLF keeps its body octets verbatim (RFC 3261 Section 7.4.2).
    #
    # @param data [String] raw SIP message string
    # @return [Array(String, String, nil)] normalized header block and optional body
    def _split_header_block(data)
      offset = 0
      previous_ending_size = 0
      data.each_line("\n") do |line|
        if line == "\r\n" || line == "\n"
          header_block = data.byteslice(0, offset - previous_ending_size)
          body = data.byteslice(offset + line.bytesize, data.bytesize)
          # Preserve the legacy normalization of wholly bare-LF text messages.
          if line == "\n" && !header_block.include?("\r\n") && previous_ending_size != 2 &&
             body.encoding != Encoding::BINARY && body.valid_encoding? &&
             !body.include?("\0") && !body.include?("\r\n")
            body = body.gsub("\n", "\r\n")
          end
          return [_normalize_line_endings(header_block), body]
        end
        offset += line.bytesize
        previous_ending_size = line.end_with?("\r\n") ? 2 : 1
      end
      [_normalize_line_endings(data), nil]
    end

    # Rebuilds stored message data from its normalized header block and original body.
    # Slices are taken on byte boundaries without transcoding.
    #
    # @param header_block [String] normalized header section
    # @param body [String, nil] body bytes exactly as received
    # @return [String] raw message string
    def _compose_message_data(header_block, body)
      return header_block if body.nil?

      compatible = Encoding.compatible?(header_block, body)
      "#{compatible ? header_block : header_block.b}#{HEADER_BODY_SEPARATOR}#{compatible ? body : body.b}"
    end

    # Normalizes bare LF line endings to CRLF for real-world compatibility.
    # RFC 3261 s.7.1 requires CRLF, but many devices, log pipelines, and
    # copy-paste workflows strip the CR. This converts a bare LF to CRLF
    # without doubling an existing CRLF.
    #
    # @param data [String] raw text
    # @return [String] text with CRLF line endings
    def _normalize_line_endings(data)
      text = data.valid_encoding? ? data : data.b
      text.gsub(/(?<!\r)\n/, "\r\n")
    end

    # Extracts heading (request or response) from first line.
    # Preserves: I2 (Request vs Response Detection), I6 (Indifferent Access)
    # Input: first_line (String, non-blank, stripped)
    # Output: Hash with indifferent access containing either :request or :response key
    # RFC Ref: RFC 3261 Section 7.1 (Requests), 7.2 (Responses)
    # Raises: SIPError if neither request nor response format matches
    #
    # @param first_line [String] non-blank, stripped first line of the SIP message
    # @param options [Hash] parsing options forwarded from {.parse}
    # @return [HashWithIndifferentAccess] hash with `:request` or `:response` key
    # @raise [SIPError] if the line matches neither a request-line nor a status-line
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
    # RFC Ref: RFC 3261 Section 7.3 (Header Fields), 7.3.1 (Header Folding)
    # Side Effect: Line numbering preserved from original message
    #
    # @param header_lines [Array<Hash>] array of hashes with `:line` (String) and `:number` (Integer) keys
    # @return [Array<GenericHeader>] ordered array of parsed header objects
    def _collect_headers(header_lines)
      headers = []

      _unfold_header_lines(header_lines).each do |entry|
        _expand_via_hops(entry).each do |expanded|
          header = Header.parse_line(expanded[:line], line_number: expanded[:number])
          headers << header if header
        end
      end

      headers
    end

    # Implements RFC 3261 Section 7.3.1 header line folding.
    # Continuation lines (starting with SP or HTAB) are appended to the
    # preceding header line, separated by a single SP.
    #
    # @param header_lines [Array<Hash>] array of hashes with `:line` (String) and `:number` (Integer) keys
    # @return [Array<Hash>] unfolded header lines with the same key structure
    def _unfold_header_lines(header_lines)
      return [] if header_lines.empty?

      result = []
      current = nil

      header_lines.each do |entry|
        line = entry[:line]
        if line =~ CONTINUATION_LINE_REGEXP
          if current
            current = { line: "#{current[:line]} #{line.lstrip}", number: current[:number] }
          end
        else
          result << current if current
          current = { line: line.strip, number: entry[:number] }
        end
      end

      result << current if current
      result
    end

    # Expands a comma-separated Via header line into one entry per hop.
    #
    # RFC 3261 Section 7.3.1 allows multiple Via values to be combined onto a
    # single header line separated by commas. Each hop begins with "SIP/version/protocol",
    # which provides an unambiguous split point even when branch param values contain
    # commas. Non-Via lines are returned unchanged as a single-element array.
    #
    # @example Single-line two-hop Via
    #   _expand_via_hops({ line: "Via: SIP/2.0/UDP h1;branch=X,SIP/2.0/UDP h2", number: 3 })
    #   # => [
    #   #   { line: "Via: SIP/2.0/UDP h1;branch=X", number: 3 },
    #   #   { line: "Via: SIP/2.0/UDP h2",          number: 3 }
    #   # ]
    #
    # @param entry [Hash] a hash with `:line` (String) and `:number` (Integer)
    # @return [Array<Hash>] one entry per hop, each with `:line` and `:number`
    def _expand_via_hops(entry)
      line = entry[:line]
      match = line.match(VIA_HEADER_PREFIX_REGEXP)
      return [entry] unless match

      key    = match[1]
      value  = line[match.end(0)..-1]
      hops   = value.split(VIA_HOP_SPLIT_REGEXP)
      return [entry] if hops.length <= 1

      hops.map { |hop| { line: "#{key}: #{hop}", number: entry[:number] } }
    end

    # Creates SIPRequest or SIPResponse instance based on heading.
    # Preserves: I3 (Type-Based Instantiation), I7 (Message Body Preservation)
    # Input: data (full message string), heading (Hash with request/response key), headers (Array)
    # Output: SIPRequest or SIPResponse instance
    # RFC Ref: RFC 3261 Section 7.1-7.2 (Message Types)
    # Raises: SIPError if heading contains neither request nor response
    #
    # @param data [String] full raw SIP message string
    # @param heading [HashWithIndifferentAccess] heading hash with `:request` or `:response` key
    # @param headers [Array<GenericHeader>] parsed header objects
    # @return [SIPRequest, SIPResponse]
    # @raise [SIPError] if the heading contains neither `:request` nor `:response`
    def _instantiate_message(data, heading, headers)
      klass = { :request => SIPRequest, :response => SIPResponse }[heading[:request] ? :request : (:response if heading[:response])]
      raise SIPError.new "Bad Message Type" unless klass

      heading_key = klass == SIPRequest ? :request : :response
      klass.new data, heading[heading_key], headers
    end

    # @param message [SIPRequest, SIPResponse] parsed message to validate
    # @param options [Hash] parsing options from {.parse}
    # @return [void]
    def _validate_strict_message!(message, options = {})
      return unless options[:strict]

      _validate_content_length!(message)
      _validate_cseq_for_request!(message)
    end

    # Validates RFC 3261 ABNF grammar rules when :validate_grammar => true is set.
    # Lenient mode (:validate_grammar => true): violations are collected but parsing continues.
    # Strict mode (:validate_grammar => true, :strict => true): raises RFCABNFError on first violation.
    # RFC Ref: RFC 3261 Section 25 (ABNF Grammar)
    #
    # @param message [SIPRequest, SIPResponse] parsed message to validate
    # @param options [Hash] parsing options from {.parse}
    # @return [void]
    # @raise [RFCABNFError] in strict mode when a grammar violation is found
    def _validate_grammar!(message, options = {})
      return unless options[:validate_grammar]

      violations = _collect_grammar_violations(message)
      return if violations.empty? || !options[:strict]

      raise RFCABNFError.new(violations.first)
    end

    # Collects RFC 3261 grammar violations from a parsed message.
    # Checks SIP version (RFC 3261 s.7), required headers (RFC 3261 s.8.1.1),
    # and response status code range (RFC 3261 s.7.2).
    #
    # @param message [SIPRequest, SIPResponse] parsed message to inspect
    # @return [Array<String>] array of human-readable violation descriptions; empty when valid
    def _collect_grammar_violations(message)
      violations = []

      version = message.heading["version"]
      if version
        stripped = version.strip
        if stripped != REQUIRED_SIP_VERSION
          violations << "SIP version must be 2.0, got #{stripped} (RFC 3261 s.7)"
        end
      end

      if message.is_a?(SIPResponse)
        code = message.status_code
        if code.nil? || code < 100 || code > 699
          violations << "Response status code #{code.inspect} is outside the valid range 100-699 (RFC 3261 s.7.2)"
        end
      end

      REQUIRED_MESSAGE_HEADERS.each do |key|
        if message.headers_by_key(key).empty?
          violations << "Missing required header: #{key} (RFC 3261 s.8.1.1)"
        end
      end

      violations
    end

    # @param message [SIPRequest, SIPResponse]
    # @return [void]
    # @raise [SIPError] if Content-Length is non-numeric or does not match body bytesize
    def _validate_content_length!(message)
      headers = message.headers_by_key("content-length")
      return if headers.nil? || headers.empty?

      # RFC 3261 Section 7.4.2 wants a decimal octet count; anything else is no length.
      raw_value = headers.first.value.to_s.strip
      raise SIPError.new("Bad Message Type") unless raw_value.match?(/^\d+$/)

      # A Content-Length spelling is recognised by the same rule stream framing uses,
      # so `l:` and `Content-Length:` are one header here as well (RFC 3261 s.7.5).
      header_block = message.data.to_s.split("\r\n\r\n", 2).first.to_s
      declared = Framing.declared_content_length(header_block)
      # RFC 3261 Section 7.4.2: repeated values that disagree declare no length.
      raise SIPError.new("Bad Message Type") if declared == false || declared.nil?

      body = message.data.to_s.split("\r\n\r\n", 2)[1] || ""
      raise SIPError.new("Bad Message Type") unless declared == body.bytesize
    end

    # @param message [SIPRequest]
    # @return [void]
    # @raise [SIPError] if CSeq method does not match the request method
    def _validate_cseq_for_request!(message)
      return unless message.is_a?(SIPRequest)

      cseq = _first_header_for(message, "cseq")
      return unless cseq

      parsed = cseq.parsed_value && cseq.parsed_value.object
      raise SIPError.new("Bad Message Type") unless parsed.is_a?(Hash)

      method = parsed["method"]
      raise SIPError.new("Bad Message Type") if method.nil? || method != message.method
    end

    # @param message [SIPRequest, SIPResponse]
    # @param key [String] header name to look up
    # @return [GenericHeader, nil] first matching header, or nil when absent
    def _first_header_for(message, key)
      headers = message.headers_by_key(key)
      return nil if headers.nil? || headers.empty?

      headers.first
    end
  end
end
