module RSIP
  # In-memory SIP Registrar implementing RFC 3261 Section 10.
  #
  # Maintains a binding store mapping address-of-record URIs (AORs) to
  # lists of contact bindings with expiration times. Supports registration,
  # de-registration, wildcard removal, and binding queries.
  #
  # All I/O and database concerns are intentionally out of scope; this class
  # is pure in-memory state and performs no network operations.
  #
  # @example Register a UA and retrieve its bindings
  #   registrar = RSIP::Registrar.new
  #   response  = registrar.process_register(register_request)
  #   bindings  = registrar.lookup("sip:alice@atlanta.com")
  class Registrar
    # Default registration expiry in seconds (RFC 3261 s.10.2.1.1).
    # @return [Integer]
    DEFAULT_EXPIRES = 3600

    # Minimum acceptable expiry in seconds (RFC 3261 s.10.3 step 7).
    # A REGISTER with an Expires value below this threshold returns 423.
    # @return [Integer]
    MIN_EXPIRES = 60

    # @return [Hash{String => Array<Hash>}] binding store keyed by AOR URI string
    attr_reader :bindings

    def initialize
      @bindings = {}
    end

    # Processes a REGISTER request per RFC 3261 Section 10.3.
    #
    # Updates the in-memory binding store and returns an appropriate SIPResponse:
    # - 200 OK with current Contact headers when processing succeeds
    # - 423 Interval Too Brief with Min-Expires header when any contact requests
    #   an expiry below {MIN_EXPIRES}
    # - 400 Bad Request for malformed or missing To header, or an invalid
    #   Contact: * with non-zero Expires
    #
    # @param request [RSIP::Message::SIPRequest] the REGISTER request to process
    # @return [RSIP::Message::SIPResponse] the response to send to the UA
    def process_register(request)
      aor = extract_aor(request)
      return build_error_response(request, 400) unless aor

      contact_headers = request.headers_by_key("contact")

      if contact_headers.empty?
        # RFC 3261 s.10.2.3: no Contact header means this is a binding query.
        prune_expired(aor)
        return build_200_with_bindings(request, aor)
      end

      # RFC 3261 s.10.3 step 8: wildcard Contact: * -- remove all bindings.
      if contact_headers.any? { |h| h.value.strip == "*" }
        return handle_wildcard(request, aor)
      end

      process_contacts(request, aor)
    end

    # Returns all active (non-expired) bindings for the given AOR.
    #
    # @param aor [String] the address-of-record URI string (e.g., "sip:alice@atlanta.com")
    # @return [Array<Hash>] list of active binding hashes with :contact, :expires_at,
    #   :call_id, and :cseq keys
    def lookup(aor)
      prune_expired(aor)
      @bindings[aor] || []
    end

    private

    # Handles the wildcard Contact: * de-registration case.
    # RFC 3261 s.10.3 step 8: Expires must be zero; any other value is a 400.
    #
    # @param request [RSIP::Message::SIPRequest]
    # @param aor [String]
    # @return [RSIP::Message::SIPResponse]
    def handle_wildcard(request, aor)
      expires_header = request.headers_by_key("expires").first
      global_expires = expires_header ? expires_header.parsed_value.object : DEFAULT_EXPIRES

      unless global_expires == 0
        return build_error_response(request, 400)
      end

      @bindings[aor] = []
      build_200_with_bindings(request, aor)
    end

    # Processes each Contact header in the REGISTER, updating or removing bindings.
    # Returns 423 if any contact requests an expiry below {MIN_EXPIRES}.
    #
    # @param request [RSIP::Message::SIPRequest]
    # @param aor [String]
    # @return [RSIP::Message::SIPResponse]
    def process_contacts(request, aor)
      expires_header = request.headers_by_key("expires").first
      global_expires = expires_header ? expires_header.parsed_value.object : DEFAULT_EXPIRES

      cseq_header = request.headers_by_key("cseq").first
      cseq_seq = cseq_header ? cseq_header.parsed_value.object["seq"] : 0

      call_id = request.call_id

      prune_expired(aor)
      @bindings[aor] ||= []

      contact_headers = request.headers_by_key("contact")
      path_vector = path_vector_from(request)

      contact_headers.each do |ch|
        raw_segments = ch.value.to_s.split(/\s*,\s*/)
        uri_array    = ch.parsed_value ? Array(ch.parsed_value.object).compact : []

        uri_array.each_with_index do |uri, idx|
          contact_uri = uri.full
          next unless contact_uri && !contact_uri.empty?

          segment        = raw_segments[idx] || raw_segments.last || ""
          contact_expires = contact_expires_from(segment, global_expires)

          if contact_expires > 0 && contact_expires < MIN_EXPIRES
            min_expires_header = Message::Header.parse_line("Min-Expires: #{MIN_EXPIRES}")
            return build_error_response(request, 423, [min_expires_header])
          end

          existing = @bindings[aor].find { |b| b[:contact] == contact_uri }

          if contact_expires == 0
            @bindings[aor].delete(existing) if existing
          else
            store_binding(
              :aor => aor,
              :contact_uri => contact_uri,
              :contact_expires => contact_expires,
              :call_id => call_id,
              :cseq => cseq_seq,
              :path_vector => path_vector,
              :existing => existing
            )
          end
        end
      end

      build_200_with_bindings(request, aor, path_vector)
    end

    # Creates or refreshes the binding for a contact.
    #
    # RFC 3327 Section 5.3: the path vector is stored with the binding.
    #
    # @param aor [String] address-of-record
    # @param contact_uri [String] contact URI string
    # @param contact_expires [Integer] binding lifetime in seconds
    # @param call_id [String] Call-ID of the REGISTER request
    # @param cseq [Integer] CSeq sequence number of the REGISTER request
    # @param path_vector [Array<String>] path URIs in header order
    # @param existing [Hash, nil] the binding to refresh, when one exists
    # @return [void]
    def store_binding(aor:, contact_uri:, contact_expires:, call_id:, cseq:, path_vector:, existing:)
      if existing
        existing[:expires_at] = Time.now + contact_expires
        existing[:call_id]    = call_id
        existing[:cseq]       = cseq
        existing[:path]       = path_vector
      else
        @bindings[aor] << {
          :contact    => contact_uri,
          :expires_at => Time.now + contact_expires,
          :call_id    => call_id,
          :cseq       => cseq,
          :path       => path_vector
        }
      end
    end

    # Builds the ordered path vector from the Path header field values.
    #
    # RFC 3327 Section 5.3: the registrar builds the vector from the Path header
    # field values and preserves their order.
    #
    # @param request [RSIP::Message::SIPRequest]
    # @return [Array<String>] path URIs in header order, empty when absent
    def path_vector_from(request)
      request.headers_by_key("path").flat_map { |header| Array(header.parsed_value&.object) }
    end

    # Extracts the per-contact expires value from a raw contact segment string.
    # The expires parameter on a Contact header is a contact-level parameter
    # (outside angle brackets), not a URI parameter.
    #
    # RFC 3261 s.10.2.1.1: expiry preference order is contact-param, then Expires header,
    # then registrar default.
    #
    # @param segment [String] a single contact value segment (e.g., "<sip:a@b.com>;expires=300")
    # @param default_expires [Integer] fallback when no per-contact expires param is found
    # @return [Integer] the expiry in seconds
    def contact_expires_from(segment, default_expires)
      # Match ;expires=N appearing after the closing > (contact-level parameter)
      m = segment.to_s.match(/>\s*(?:;[^;]*)*;expires\s*=\s*(\d+)/i)
      m ? m[1].to_i : default_expires
    end

    # Extracts the AOR URI string from the To header of the request.
    #
    # @param request [RSIP::Message::SIPRequest]
    # @return [String, nil] the AOR URI string, or nil if the To header is absent or unparseable
    def extract_aor(request)
      to_headers = request.headers_by_key("to")
      return nil if to_headers.empty?

      uri = to_headers.first.parsed_value.object
      return nil unless uri && uri.respond_to?(:full)

      uri.full.presence
    end

    # Removes bindings for +aor+ whose :expires_at time has passed.
    #
    # @param aor [String]
    # @return [void]
    def prune_expired(aor)
      return unless @bindings[aor]

      now = Time.now
      @bindings[aor].reject! { |b| b[:expires_at] <= now }
    end

    # Builds a 200 OK response with Contact headers for each active binding.
    #
    # @param request [RSIP::Message::SIPRequest]
    # @param aor [String]
    # @param path_vector [Array<String>, nil] a vector already built for this
    #   request, when the caller has one
    # @return [RSIP::Message::SIPResponse]
    def build_200_with_bindings(request, aor, path_vector = nil)
      prune_expired(aor)
      active   = @bindings[aor] || []
      now      = Time.now

      contact_headers = active.map do |b|
        remaining = [((b[:expires_at] - now)).to_i, 0].max
        Message::Header.parse_line("Contact: <#{b[:contact]}>;expires=#{remaining}")
      end

      # RFC 3327 Section 5.3: the registrar copies the Path header field values
      # into a Path header field in the successful response.
      path_vector ||= path_vector_from(request)
      unless path_vector.empty?
        path_value = path_vector.map { |uri| "<#{uri}>" }.join(", ")
        contact_headers << Message::Header.parse_line("Path: #{path_value}")
      end

      request.build_sip_response(200, contact_headers)
    end

    # Builds an error response from the given request.
    #
    # @param request [RSIP::Message::SIPRequest]
    # @param status [Integer] SIP response status code
    # @param extra_headers [Array<RSIP::Message::Header::GenericHeader>] additional headers to include
    # @return [RSIP::Message::SIPResponse]
    def build_error_response(request, status, extra_headers = [])
      request.build_sip_response(status, extra_headers)
    end
  end
end
