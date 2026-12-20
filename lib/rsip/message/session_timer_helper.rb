module RSIP
  module Message
    # Helpers for RFC 4028 (Session Timers in the Session Initiation Protocol).
    #
    # RFC 4028 extends SIP to allow sessions to be periodically refreshed via
    # re-INVITE or UPDATE requests. This prevents sessions from persisting when
    # one endpoint has unexpectedly disconnected. Both endpoints negotiate the
    # session interval and which party is responsible for sending the refresh.
    #
    # This module provides:
    # - {.session_timer_headers} -- returns Session-Expires and Min-SE headers
    #   for outgoing INVITE/re-INVITE requests
    # - {.session_timer_params}     -- extracts negotiated timer parameters from
    #   a response or request
    # - {.refresh_required?}        -- tests whether a session has passed its
    #   refresh deadline
    # - {.refresher?}               -- tests whether the local UA should send the
    #   refresh based on negotiated refresher parameter
    #
    # @see https://tools.ietf.org/html/rfc4028 RFC 4028
    module SessionTimerHelper
      module_function

      # Default session interval in seconds (RFC 4028 Section 4 recommended minimum: 1800s).
      DEFAULT_SESSION_EXPIRES = 1800

      # Minimum session interval allowed per RFC 4028 Section 4. UAs MUST NOT
      # use a session interval below this value.
      MIN_SESSION_EXPIRES = 90

      # Adds Session-Expires and Min-SE headers to a SIP message (typically an
      # outgoing INVITE or re-INVITE) to request session timer support.
      #
      # RFC 4028 Section 7.4: a UAC that wishes to use session timers SHOULD
      # include Session-Expires and MAY include Min-SE in a request.
      #
      # This method does NOT mutate the supplied headers array in place -- it
      # returns the new Header objects so the caller can append them.
      #
      # @param session_expires [Integer] requested session interval in seconds
      #   (default {DEFAULT_SESSION_EXPIRES})
      # @param min_se [Integer] minimum session interval the UA will accept in
      #   seconds (default {MIN_SESSION_EXPIRES})
      # @param refresher [String, nil] optional "refresher" param: "uac" or "uas".
      #   Omit to let the remote decide.
      # @return [Array<RSIP::Message::Header::GenericHeader>] header objects to append
      def session_timer_headers(session_expires: DEFAULT_SESSION_EXPIRES, min_se: MIN_SESSION_EXPIRES, refresher: nil)
        se_value = session_expires.to_s
        se_value += ";refresher=#{refresher}" if refresher

        headers = []
        headers << Header.parse_line("Session-Expires: #{se_value}")
        headers << Header.parse_line("Min-SE: #{min_se}")
        headers
      end

      # Extracts session timer parameters from a SIP request or response.
      #
      # Returns a Hash with:
      # - +"session_expires"+ (Integer, nil) -- negotiated interval from Session-Expires
      # - +"min_se"+ (Integer, nil)          -- minimum from Min-SE
      # - +"refresher"+ (String, nil)        -- "uac" or "uas" if present in Session-Expires
      #
      # Returns an empty Hash if no Session-Expires header is present.
      #
      # @param message [RSIP::Message::SIPRequest, RSIP::Message::SIPResponse]
      # @return [Hash]
      def session_timer_params(message)
        result = {}

        se_headers = message.headers_by_key("session-expires")
        if se_headers && !se_headers.empty?
          pv = se_headers.first.parsed_value
          if pv
            obj = pv.object
            if obj.is_a?(Hash)
              result["session_expires"] = obj["expires"]
              result["refresher"] = obj.dig("params", "refresher")
            else
              # fallback: raw value -- nil for unparseable input
              raw = obj.to_s.strip
              result["session_expires"] = raw.match?(/\A\d+\z/) ? raw.to_i : nil
            end
          end
        end

        min_se_headers = message.headers_by_key("min-se")
        if min_se_headers && !min_se_headers.empty?
          pv = min_se_headers.first.parsed_value
          if pv
            obj = pv.object
            result["min_se"] = if obj.is_a?(Hash)
                                 obj["expires"]
                               else
                                 raw = obj.to_s.strip
                                 raw.match?(/\A\d+\z/) ? raw.to_i : nil
                               end
          end
        end

        result
      end

      # Returns true when a session refresh is overdue.
      #
      # RFC 4028 Section 7.4: the refresher MUST send a refresh before the
      # session interval expires. The recommended practice is to refresh at
      # half the session interval.
      #
      # @param last_refresh_at [Time] time the last INVITE/UPDATE refresh was sent or received
      # @param session_expires [Integer] negotiated session interval in seconds
      # @param refresh_fraction [Float] fraction of the interval at which to refresh (default 0.5)
      # @return [Boolean]
      def refresh_required?(last_refresh_at, session_expires, refresh_fraction: 0.5)
        return false unless last_refresh_at && session_expires&.positive?

        elapsed = Time.now - last_refresh_at
        elapsed >= (session_expires * refresh_fraction)
      end

      # Returns true when the local UA should act as the session timer refresher
      # for the given role and negotiated refresher parameter.
      #
      # RFC 4028 Section 7.4:
      # - If refresher=uac, the UAC must refresh.
      # - If refresher=uas, the UAS must refresh.
      #
      # When the parameter is absent the answer depends on the role. RFC 4028
      # Section 7.2: a UAC that requested the timer and got a 2xx without a
      # Session-Expires header follows the Section 7.2 procedures as if the
      # parameter were "uac", so it refreshes. RFC 4028 Section 7.3 Table 2: the
      # UAS always sets the parameter in its own 2xx, and with no parameter in
      # the request it picks "uas" or "uac", so a nil parameter at a UAS decides
      # nothing.
      #
      # @param role [Symbol] +:uac+ or +:uas+
      # @param refresher [String, nil] "uac", "uas", or nil
      # @return [Boolean, nil] true when this role refreshes, false when the peer
      #   refreshes, nil when the choice is still open
      def refresher?(role, refresher)
        return false unless %i[uac uas].include?(role)
        return true if refresher.nil? && role == :uac
        return nil if refresher.nil?

        refresher.to_s.downcase == role.to_s
      end
    end
  end
end
