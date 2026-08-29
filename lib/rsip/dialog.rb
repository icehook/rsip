module RSIP
    # RFC 3261 Section 12 - Dialog State Machine
    #
    # Tracks the lifecycle of a SIP dialog: a peer-to-peer SIP relationship
    # between two user agents that persists for some time. A dialog is
    # identified by a Call-ID, local tag, and remote tag (RFC 3261 Section 12.1.2).
    #
    # RFC 3261 Section 12: overview of the SIP dialog concept.
    # RFC 3261 Section 12.1: dialog creation.
    # RFC 3261 Section 12.2: in-dialog requests and responses.
    #
    # @example Create a UAC-side dialog from an INVITE and its 200 OK
    #   dialog = RSIP::Dialog.from_uac(invite_request, ok_response)
    #   dialog.state  # => :confirmed
    class Dialog
    # RFC 3261 Section 12.1.2: valid dialog states.
    # A dialog progresses :early -> :confirmed -> :terminated.
    # @return [Array<Symbol>]
    STATES = %i[early confirmed terminated].freeze

    # Matches the tag parameter in a raw To/From header value string.
    # RFC 3261 Section 20.10 / 20.20: tag-param = "tag" EQUAL token.
    # RFC 3261 Section 12.1.1: tags MUST be globally unique.
    TAG_REGEXP = /(?:^|[>;,])\s*tag\s*=\s*([^\s;,>]+)/i.freeze

    # @return [String] Call-ID shared by both dialog participants
    # @return [String, nil] local dialog tag (To tag from the UAS perspective, From tag from UAC)
    # @return [String, nil] remote dialog tag
    # @return [Symbol] current dialog state (:early, :confirmed, or :terminated)
    # @return [Integer, nil] last local CSeq sequence number
    # @return [Integer, nil] last remote CSeq sequence number
    # @return [Array<SIPURI>] route set (frozen)
    # @return [SIPURI, nil] remote target URI (from Contact header)
    # @return [SIPURI, nil] local party URI (AOR without tag)
    # @return [SIPURI, nil] remote party URI (AOR without tag)
    attr_reader :call_id, :local_tag, :remote_tag, :state,
                :local_cseq, :remote_cseq, :route_set, :remote_target,
                :local_uri, :remote_uri, :session_expires, :refresher

    # RFC 3261 Section 12.1.2 - Construct a dialog from the UAC perspective.
    #
    # Called after the UAC sends an INVITE and receives a provisional (1xx)
    # or final 2xx response. State is :early for 1xx, :confirmed for 2xx.
    #
    # RFC 3261 Section 12.1.2: UAC dialog construction from response.
    # RFC 3261 Section 12.1.2: route set is the Record-Route from the response, reversed.
    #
    # @param request [SIPRequest] the SIPRequest (e.g. INVITE) that initiated the dialog
    # @param response [SIPResponse] the SIPResponse (1xx or 2xx) received in reply
    # @return [Dialog]
    def self.from_uac(request, response)
      call_id    = _extract_call_id(request)
      local_tag  = _extract_tag(request, "from")
      remote_tag = _extract_tag(response, "to")

      state = response.status_code.to_i < 200 ? :early : :confirmed

      local_cseq  = _extract_cseq_seq(request)
      remote_cseq = nil

      # RFC 3261 Section 12.1.2: route set from Record-Route in response, reversed
      route_set     = _extract_record_routes(response).reverse
      remote_target = _extract_contact_uri(response)

      # RFC 3261 Section 12.1.2: local URI is the From URI; remote URI is the To URI
      local_uri  = _extract_aor_uri(request, "from")
      remote_uri = _extract_aor_uri(response, "to")

      new(
        :call_id       => call_id,
        :local_tag     => local_tag,
        :remote_tag    => remote_tag,
        :state         => state,
        :local_cseq    => local_cseq,
        :remote_cseq   => remote_cseq,
        :route_set     => route_set,
        :remote_target => remote_target,
        :local_uri     => local_uri,
        :remote_uri    => remote_uri
      )
    end

    # RFC 3261 Section 12.1.1 - Construct a dialog from the UAS perspective.
    #
    # Called after the UAS receives an INVITE. State is :early until the UAS
    # sends a 2xx. The caller must supply the local_tag that the UAS will
    # place in its To header.
    #
    # RFC 3261 Section 12.1.1: UAS dialog construction from request.
    # RFC 3261 Section 12.1.1: route set is the Record-Route from the request, in order.
    #
    # @param request [SIPRequest] the SIPRequest (INVITE) received by the UAS
    # @param local_tag [String] the tag the UAS assigns to this dialog (To tag in responses)
    # @return [Dialog]
    def self.from_uas(request, local_tag:)
      call_id    = _extract_call_id(request)
      remote_tag = _extract_tag(request, "from")

      local_cseq  = nil
      remote_cseq = _extract_cseq_seq(request)

      # RFC 3261 Section 12.1.1: route set from Record-Route in request, in order
      route_set     = _extract_record_routes(request)
      remote_target = _extract_contact_uri(request)

      # RFC 3261 Section 12.1.1: local URI is the To URI (UAS side); remote URI is the From URI
      local_uri  = _extract_aor_uri(request, "to")
      remote_uri = _extract_aor_uri(request, "from")

      new(
        :call_id       => call_id,
        :local_tag     => local_tag,
        :remote_tag    => remote_tag,
        :state         => :early,
        :local_cseq    => local_cseq,
        :remote_cseq   => remote_cseq,
        :route_set     => route_set,
        :remote_target => remote_target,
        :local_uri     => local_uri,
        :remote_uri    => remote_uri
      )
    end

    # @param call_id [String] Call-ID for this dialog
    # @param local_tag [String, nil] local tag (To tag for UAS, From tag for UAC)
    # @param remote_tag [String, nil] remote tag
    # @param state [Symbol] initial dialog state (:early, :confirmed, or :terminated)
    # @param local_cseq [Integer, nil] initial local CSeq sequence number
    # @param remote_cseq [Integer, nil] initial remote CSeq sequence number
    # @param route_set [Array<SIPURI>] initial route set
    # @param remote_target [SIPURI, nil] remote target URI from Contact header
    # @param local_uri [SIPURI, nil] local party AOR URI (without tag)
    # @param remote_uri [SIPURI, nil] remote party AOR URI (without tag)
    # @raise [SIPError] if +state+ is not one of {STATES}
    def initialize(call_id:, local_tag:, remote_tag:, state:,
                   local_cseq:, remote_cseq:, route_set:, remote_target:,
                   local_uri: nil, remote_uri: nil,
                   session_expires: nil, refresher: nil)
      @call_id       = call_id
      @local_tag     = local_tag
      @remote_tag    = remote_tag
      @state         = state.to_sym
      @local_cseq    = local_cseq
      @remote_cseq   = remote_cseq
      @route_set     = Array(route_set).freeze
      @remote_target = remote_target
      @local_uri     = local_uri
      @remote_uri    = remote_uri
      @session_expires = session_expires
      @refresher       = refresher

      unless STATES.include?(@state)
        raise SIPError, "Invalid dialog state: #{state}"
      end
    end

    # Returns true when the dialog uses the session timer refresh mechanism
    # (i.e., a Session-Expires value has been negotiated).
    # RFC 4028: the session timer is active only after expiration negotiation.
    #
    # @return [Boolean]
    def session_timer_active?
      !@session_expires.nil?
    end

    # RFC 3261 Section 12.1.2 - Dialog ID is Call-ID + local-tag + remote-tag.
    #
    # RFC 3261 Section 12.1.2: a dialog is uniquely identified by the triple
    # (Call-ID, local-tag, remote-tag).
    #
    # @return [String] colon-separated dialog identifier
    def id
      "#{call_id}:#{local_tag}:#{remote_tag}"
    end

    # RFC 3261 Section 12.2.2 - Validate an in-dialog request received from the remote.
    #
    # Checks: Call-ID match, From/To tag match, and CSeq ordering.
    # ACK and CANCEL are exempt from CSeq increment checks.
    # Raises SIPError if the dialog is terminated.
    # Raises SIPParserError for any validation failure.
    # Returns true on success.
    #
    # RFC 3261 Section 12.2.2: server behavior for processing in-dialog requests.
    # RFC 3261 Section 17.2.3: ACK and CANCEL reuse the INVITE CSeq.
    #
    # @param request [SIPRequest] the in-dialog request to validate
    # @return [true]
    # @raise [SIPError] if the dialog is terminated
    # @raise [SIPParserError] if Call-ID, tags, or CSeq are invalid
    def validate_in_dialog_request(request)
      raise SIPError, "Dialog is terminated" if state == :terminated

      req_call_id = self.class._extract_call_id(request)
      unless req_call_id == call_id
        raise SIPParserError, "Call-ID mismatch: expected #{call_id}, got #{req_call_id}"
      end

      req_from_tag = self.class._extract_tag(request, "from")
      unless req_from_tag == remote_tag
        raise SIPParserError,
              "From tag mismatch: expected #{remote_tag}, got #{req_from_tag}"
      end

      req_to_tag = self.class._extract_tag(request, "to")
      unless req_to_tag == local_tag
        raise SIPParserError,
              "To tag mismatch: expected #{local_tag}, got #{req_to_tag}"
      end

      req_method = request.method

      # RFC 3261 Section 12.2.2: ACK and CANCEL reuse the same CSeq as the
      # request they acknowledge/cancel; they do not require an increment.
      unless req_method == "ACK" || req_method == "CANCEL"
        req_cseq = self.class._extract_cseq_seq(request)
        if remote_cseq && req_cseq <= remote_cseq
          raise SIPParserError,
                "CSeq out of order: received #{req_cseq}, expected > #{remote_cseq}"
        end
        @remote_cseq = req_cseq
      end

      true
    end

    # RFC 3261 Section 12.2.1.1 - Compute routing for a new in-dialog request.
    #
    # Returns a Hash with:
    #   :request_uri - the URI to set as the Request-URI
    #   :route_set   - ordered Array of URIs to add as Route headers
    #
    # Routing rules:
    # - Empty route set: target is remote_target directly.
    # - First route has lr parameter (loose routing): keep remote_target as
    #   Request-URI and prepend the full route set as Route headers.
    # - First route lacks lr (strict routing): first route becomes Request-URI,
    #   remote_target is appended to the remaining route entries.
    #
    # RFC 3261 Section 12.2.1.1: constructing the Route header.
    # RFC 3261 Section 16.12: loose vs strict routing behavior.
    #
    # @param request [SIPRequest] the request being routed (used for future extension)
    # @return [Hash] with keys :request_uri (SIPURI) and :route_set (Array<SIPURI>)
    # @raise [SIPError] if the dialog is terminated
    def route_request(request)
      raise SIPError, "Dialog is terminated" if state == :terminated

      if route_set.empty?
        { :request_uri => remote_target, :route_set => [] }
      elsif _has_lr_param?(route_set.first)
        { :request_uri => remote_target, :route_set => route_set.dup }
      else
        { :request_uri => route_set.first,
          :route_set   => route_set[1..-1] + [remote_target].compact }
      end
    end

    # State transitions

    # Transition from :early to :confirmed (RFC 3261 Section 12.1.2).
    # Raises SIPError if the dialog is not in the :early state.
    #
    # RFC 3261 Section 12.1.2: dialog is confirmed on receipt of 2xx response.
    #
    # @return [self]
    # @raise [SIPError] if not currently in the :early state
    def confirm!
      raise SIPError, "Cannot confirm dialog in state: #{state}" unless state == :early
      @state = :confirmed
      self
    end

    # Transition to :terminated from any non-terminated state.
    # Raises SIPError if the dialog is already terminated.
    #
    # RFC 3261 Section 12.3: dialogs terminate on receipt of BYE or error responses.
    #
    # @return [self]
    # @raise [SIPError] if already in the :terminated state
    def terminate!
      raise SIPError, "Dialog is already terminated" if state == :terminated
      @state = :terminated
      self
    end

    # Returns true when the dialog is in the :early state.
    # RFC 3261 Section 12.1: early dialogs are created by provisional (1xx) responses.
    # @return [Boolean]
    def early?
      state == :early
    end

    # Returns true when the dialog is in the :confirmed state.
    # RFC 3261 Section 12.1.2: confirmed dialogs are created by 2xx responses.
    # @return [Boolean]
    def confirmed?
      state == :confirmed
    end

    # Returns true when the dialog is in the :terminated state.
    # RFC 3261 Section 12.3: dialogs are terminated by BYE or error responses.
    # @return [Boolean]
    def terminated?
      state == :terminated
    end

    # RFC 4028 Section 4 — Negotiate the session timer from a SIP message's
    # Session-Expires and Min-SE headers.
    #
    # Extracts the session expiration interval and the refresher role from the
    # message. Returns the negotiated session_expires value (Integer, seconds)
    # and sets +@session_expires+ and +@refresher+ on this dialog.
    #
    # RFC 4028 Section 4: the Session-Expires header contains the proposed or
    # agreed session interval. The +refresher+ parameter indicates which party
    # (uac or uas) is responsible for sending the refresh. The Min-SE header
    # (if present) sets the floor for the session interval.
    #
    # @param message [SIPRequest, SIPResponse] message containing Session-Expires
    #   and optionally Min-SE headers
    # @return [Integer, nil] negotiated session_expires in seconds, or nil when
    #   no Session-Expires header is present
    def negotiate_session_timer(message)
      se_headers = message.headers_by_key("session-expires")
      return nil if se_headers.empty?

      pv = se_headers.first.parsed_value
      return nil unless pv && pv.object.is_a?(Hash)

      obj = pv.object
      expires = obj["expires"]
      return nil unless expires.is_a?(Integer) && expires.positive?

      # Check Min-SE floor (RFC 4028 Section 4).
      min_se_headers = message.headers_by_key("min-se")
      unless min_se_headers.empty?
        min_pv = min_se_headers.first.parsed_value
        if min_pv && min_pv.object.is_a?(Hash)
          min_se = min_pv.object["expires"]
          expires = min_se if min_se.is_a?(Integer) && min_se > expires
        end
      end

      # RFC 4028 Section 4: minimum 90 seconds.
      expires = 90 if expires < 90

      @session_expires = expires

      params = obj["params"] || {}
      refresher_val = params["refresher"]
      @refresher = case refresher_val.to_s.downcase
                   when "uac" then :uac
                   when "uas" then :uas
                   end

      expires
    end

    # Returns the recommended refresh interval as a fraction of the session
    # expiration (RFC 4028 Section 4 recommends half the session interval).
    # Returns nil when no session timer is active.
    #
    # @return [Integer, nil] refresh interval in seconds
    def session_timer_refresh_interval
      return nil unless @session_expires

      [(@session_expires / 2.0).ceil, 1].max
    end

    # Returns true when the session is due for a refresh operation.
    #
    # @param now [Integer] current time in epoch seconds
    # @param session_started_at [Integer] session start time in epoch seconds
    # @return [Boolean] true when the session has passed the refresh deadline
    def refresh_due?(now, session_started_at)
      return false unless @session_expires

      elapsed = now - session_started_at
      elapsed >= (@session_expires - session_timer_refresh_interval)
    end

    # Returns a Hash of the dialog's full state with String keys,
    # suitable for JSON serialization and Redis storage.
    #
    # @return [Hash<String, Object>]
    def to_h
      {
        "version"       => 1,
        "call_id"       => @call_id,
        "local_tag"     => @local_tag,
        "remote_tag"    => @remote_tag,
        "state"         => @state.to_s,
        "local_cseq"    => @local_cseq,
        "remote_cseq"   => @remote_cseq,
        "route_set"     => @route_set.map(&:to_h),
        "remote_target" => @remote_target&.to_h,
        "local_uri"     => @local_uri&.to_h,
        "remote_uri"    => @remote_uri&.to_h,
        "session_expires" => @session_expires,
        "refresher"      => @refresher&.to_s,
      }
    end

    # Reconstruct a Dialog from the Hash produced by {#to_h}.
    # RFC 3261 Section 12.1.2: dialog state is reconstructed for persistence.
    #
    # @param h [Hash] the Hash returned by {#to_h}
    # @return [Dialog]
    def self.from_h(h)
      sip_uri = RSIP::Message::SIPURI
      route_set = Array(h["route_set"]).map { |u| sip_uri.new(u) }
      remote_target = h["remote_target"] ? sip_uri.new(h["remote_target"]) : nil
      local_uri     = h["local_uri"]     ? sip_uri.new(h["local_uri"])     : nil
      remote_uri    = h["remote_uri"]    ? sip_uri.new(h["remote_uri"])    : nil
      refresher_val = h["refresher"].to_s.empty? ? nil : h["refresher"].to_sym

      new(
        :call_id       => h["call_id"],
        :local_tag     => h["local_tag"],
        :remote_tag    => h["remote_tag"],
        :state         => h["state"].to_sym,
        :local_cseq    => h["local_cseq"],
        :remote_cseq   => h["remote_cseq"],
        :route_set     => route_set,
        :remote_target => remote_target,
        :local_uri     => local_uri,
        :remote_uri    => remote_uri,
        :session_expires => h["session_expires"],
        :refresher       => refresher_val
      )
    end

    # Extract the tag parameter from the first To or From header in a message.
    # RFC 3261 Section 20.10 / 20.20: tag-param = "tag" EQUAL token.

    # -- Class-level extraction helpers (public for testability) --

    # Extract the tag parameter from the first To or From header in a message.
    # RFC 3261 Section 20.10 / 20.20: tag-param = "tag" EQUAL token.
    #
    # @param message [SIPRequest, SIPResponse] message to extract from
    # @param header_key [String] "to" or "from"
    # @return [String, nil] tag value, or nil when absent
    def self._extract_tag(message, header_key)
      headers = message.headers_by_key(header_key)
      return nil if headers.empty?
      m = headers.first.value.to_s.match(TAG_REGEXP)
      m ? m[1] : nil
    end

    # Extract the Call-ID string from a message.
    # RFC 3261 Section 20.8: Call-ID header identifies the call leg.
    #
    # @param message [SIPRequest, SIPResponse]
    # @return [String, nil]
    def self._extract_call_id(message)
      headers = message.headers_by_key("call-id")
      return nil if headers.empty?
      headers.first.parsed_value&.object
    end

    # Extract the CSeq sequence number (Integer) from a message.
    # RFC 3261 Section 20.16: CSeq header contains a sequence number and method.
    #
    # @param message [SIPRequest, SIPResponse]
    # @return [Integer, nil]
    def self._extract_cseq_seq(message)
      headers = message.headers_by_key("cseq")
      return nil if headers.empty?
      headers.first.parsed_value&.object&.[]("seq")
    end

    # Return an ordered Array of SIPURI objects from all Record-Route headers.
    # RFC 3261 Section 20.30: Record-Route header accumulates proxy URIs for routing.
    #
    # @param message [SIPRequest, SIPResponse]
    # @return [Array<SIPURI>]
    def self._extract_record_routes(message)
      message.sip_uris_by_key("record-route")
    end

    # Return the first Contact URI from a message, or nil.
    # RFC 3261 Section 20.10: Contact header provides a URI for future requests within the dialog.
    #
    # @param message [SIPRequest, SIPResponse]
    # @return [SIPURI, nil]
    def self._extract_contact_uri(message)
      message.sip_uris_by_key("contact").first
    end

    # Return the AOR URI (without tag) from a To or From header in a message.
    # RFC 3261 Section 12.1: dialog stores local and remote URIs for use in subsequent requests.
    #
    # @param message [SIPRequest, SIPResponse]
    # @param header_key [String] "to" or "from"
    # @return [SIPURI, nil]
    def self._extract_aor_uri(message, header_key)
      message.sip_uris_by_key(header_key).first
    end

    private

    # Returns true if the given SIPURI has the lr parameter set.
    # The RSIP parser places URI parameters with no @-sign host into user.params,
    # so we check both locations for maximum compatibility.
    #
    # RFC 3261 Section 16.12: the lr parameter signals loose-routing behavior.
    # RFC 3261 Appendix B: loose routing replaces the strict routing model of RFC 2543.
    #
    # @param uri [SIPURI, nil] URI to inspect
    # @return [Boolean]
    def _has_lr_param?(uri)
      return false unless uri
      sip_user    = uri.user
      user_params = (sip_user.respond_to?(:params) && sip_user.params) || {}
      uri_params  = (uri.respond_to?(:params) && uri.params) || {}
      user_params.key?("lr") || uri_params.key?("lr")
    end
  end
end
