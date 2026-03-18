module RSIP
  # RFC 3261 Section 12: Dialog state, request routing, and validation.
  #
  # A Dialog represents a peer-to-peer SIP relationship between two user agents.
  # It is identified by a call-id, a local tag, and a remote tag.
  class Dialog
    DIALOG_STATES = %i[early confirmed terminated].freeze

    # RFC 3261 Section 12.2 / Section 15: methods that require confirmed dialog state.
    METHODS_REQUIRING_CONFIRMED = %w[BYE].freeze

    attr_reader :call_id, :local_tag, :remote_tag, :state, :route_set, :last_cseq

    # Initializes a new Dialog.
    #
    # call_id:    String  - the Call-ID of this dialog
    # local_tag:  String  - the tag on the From header of requests sent by the local UA
    # remote_tag: String  - the tag on the To header of requests sent by the local UA (nil in early state)
    # state:      Symbol  - :early, :confirmed, or :terminated (default: :early)
    # route_set:  Array   - ordered list of URI strings from Record-Route headers (default: [])
    # last_cseq:  Integer - the last CSeq sequence number seen in this dialog (default: 0)
    def initialize(call_id:, local_tag:, remote_tag: nil, state: :early, route_set: [], last_cseq: 0)
      @call_id = call_id
      @local_tag = local_tag
      @remote_tag = remote_tag
      @state = state
      @route_set = route_set || []
      @last_cseq = last_cseq
    end

    attr_writer :state, :last_cseq

    # RFC 3261 Section 12.2.2: Validate that a request belongs to this dialog.
    #
    # Checks:
    # - To tag MUST match dialog's remote tag
    # - From tag MUST match dialog's local tag
    # - Call-ID MUST match
    # - CSeq number MUST be > previous
    # - Max-Forwards MUST be > 0 (if present)
    #
    # Returns true if all checks pass, or an Array of error strings describing failures.
    def validate_in_dialog_request(request)
      errors = []

      to_tag = _extract_tag_from_header(request.headers_by_key("to").first)
      from_tag = _extract_tag_from_header(request.headers_by_key("from").first)
      req_call_id = request.call_id
      cseq_num = _extract_cseq_number(request)
      max_fwd = _extract_max_forwards(request)

      # RFC 3261 Section 12.2.2: To tag must match remote tag
      errors << "To tag must match dialog remote tag" unless to_tag == @remote_tag
      # RFC 3261 Section 12.2.2: From tag must match local tag
      errors << "From tag must match dialog local tag" unless from_tag == @local_tag
      # RFC 3261 Section 12.2.2: Call-ID must match
      errors << "Call-ID must match dialog call ID" unless req_call_id == @call_id
      # RFC 3261 Section 12.2.2: CSeq must be strictly greater than previous
      errors << "CSeq must be greater than previous" unless cseq_num && cseq_num > @last_cseq
      # RFC 3261 Section 6.37: Max-Forwards must be > 0
      errors << "Max-Forwards must be greater than 0" if max_fwd && max_fwd <= 0

      errors.empty? ? true : errors
    end

    # RFC 3261 Section 12.2.1.1: Apply the dialog's route set to a request.
    #
    # Builds Route headers from the stored route set and prepends them to the
    # request's header list.  Handles both loose-routing (lr parameter present
    # on the first route) and strict-routing cases.
    #
    # Returns the (modified) request.
    def apply_route_set(request)
      return request if @route_set.nil? || @route_set.empty?

      # Remove any existing Route headers already present on the request
      non_route_headers = request.headers.reject { |h| h.is_a?(RSIP::Message::Header::RouteHeader) }

      first_route = @route_set.first.to_s

      if _loose_route?(first_route)
        # RFC 3261 Section 12.2.1.1 (loose routing): place all route set entries
        # into Route headers; request URI remains the remote target URI.
        route_headers = @route_set.map { |uri| _build_route_header(uri) }
        request.headers = route_headers + non_route_headers
      else
        # RFC 3261 Section 12.2.1.1 (strict routing): first route entry becomes
        # the request URI (caller's responsibility); remaining entries go into
        # Route headers.  We insert the remaining routes here.
        remaining = @route_set[1..]
        route_headers = remaining.map { |uri| _build_route_header(uri) }
        request.headers = route_headers + non_route_headers
      end

      request
    end

    # RFC 3261 Section 6.37 / Section 16.3: Detect forwarding loops and excessive hops.
    #
    # Checks:
    # - Max-Forwards <= 0: returns :max_forwards_exceeded
    # - Duplicate Via branch parameter: returns :loop_detected
    # - No issue: returns nil
    def detect_and_prevent_loops(request)
      max_fwd = _extract_max_forwards(request)
      return :max_forwards_exceeded if max_fwd && max_fwd <= 0

      branches = request.headers_by_key("via").map { |h| _extract_via_branch(h) }.compact
      return :loop_detected if branches.length > branches.uniq.length

      nil
    end

    # RFC 3261 Section 12.2 / Section 15: Check whether this dialog can process
    # the given SIP method.
    #
    # Rules:
    # - No method is allowed once the dialog is terminated.
    # - BYE is only allowed when the dialog is confirmed.
    #
    # Returns true if the method is permitted, false otherwise.
    def can_handle_method?(method)
      return false if @state == :terminated

      if METHODS_REQUIRING_CONFIRMED.include?(method.to_s.upcase)
        return @state == :confirmed
      end

      true
    end

    private

    # Extract the ;tag= parameter value from a To or From header's raw value string.
    # The tag sits outside the angle-bracket URI, e.g.: <sip:user@host>;tag=abc123
    def _extract_tag_from_header(header)
      return unless header

      value = header.value.to_s
      # Isolate the portion after the closing angle bracket (header-level params)
      after_uri = value.include?(">") ? value.split(">", 2).last : value
      m = after_uri.match(/(?:\A|[;,\s])tag\s*=\s*([\w.\-]+)/i)
      m ? m[1] : nil
    end

    # Extract the CSeq sequence number from the request's CSeq header.
    def _extract_cseq_number(request)
      header = request.headers_by_key("cseq").first
      return unless header

      header.parsed_value&.object&.fetch("seq", nil)
    end

    # Extract the integer value of the Max-Forwards header, or nil if absent/non-numeric.
    def _extract_max_forwards(request)
      header = request.headers_by_key("max-forwards").first
      return unless header

      v = header.value.to_s.strip
      v.match?(/\A\d+\z/) ? v.to_i : nil
    end

    # Extract the branch parameter from a Via header's parsed value.
    def _extract_via_branch(via_header)
      return unless via_header

      via_header.parsed_value&.object&.dig("params", "branch")
    end

    # Return true if the route URI uses loose routing (contains the lr parameter).
    def _loose_route?(uri_str)
      uri_str.match?(/[;>]lr\b/i) || uri_str.end_with?(";lr") || uri_str.include?(";lr;") || uri_str.include?(";lr>")
    end

    # Build a RouteHeader object for the given URI string.
    def _build_route_header(uri)
      uri_str = uri.to_s
      formatted = uri_str.start_with?("<") ? uri_str : "<#{uri_str}>"
      RSIP::Message::Header::RouteHeader.new("Route", formatted)
    end
  end
end
