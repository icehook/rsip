module RSIP
  module Message
    # Helpers for RFC 5009 (P-Early-Media).
    #
    # RFC 5009 defines a header field a network entity can use to request
    # authorization for early media in a dialog, or to change a previous
    # authorization request. Directions follow the SDP convention:
    # "sendrecv", "sendonly", "recvonly", and "inactive".
    #
    # Media gating itself is outside the scope of RFC 5009 (Section 7), so this
    # module covers only the header field: reading the direction parameters,
    # resolving them against the SDP media lines, and emitting a header value.
    #
    # This module provides:
    # - {.directions}              -- ordered direction parameters, other params discarded
    # - {.gated?}                  -- whether the "gated" parameter is present
    # - {.authorization_request?}  -- whether the header requests early media
    # - {.directions_for}          -- direction per SDP media line
    # - {.add_early_media}         -- appends a P-Early-Media header
    #
    # @see https://tools.ietf.org/html/rfc5009 RFC 5009
    module EarlyMediaHelper
      extend self

      # Header field name, RFC 5009 Section 11.1. The RFC registers no short form.
      EARLY_MEDIA_HEADER_NAME = "P-Early-Media".freeze

      # RFC 5009 Section 9: the direction parameters, in SDP order.
      DIRECTION_PARAMS = %w[sendrecv sendonly recvonly inactive].freeze

      # RFC 5009 Section 8: the non-direction parameter that reports an upstream
      # entity already gating the early media. RFC 5009 Section 9 uses "," as the
      # separator between em-params.
      GATED_PARAM = "gated".freeze
      PARAM_SEPARATOR = ",".freeze

      # Returns the early media direction parameters in the order they appear.
      #
      # RFC 5009 Section 8: the header field includes one or more direction
      # parameters, each "sendrecv", "sendonly", "recvonly", or "inactive", and
      # each applies, in order, to the media lines of the corresponding SDP.
      # Unrecognized parameters SHALL be silently discarded. Non-direction
      # parameters are ignored for purposes of early media authorization.
      #
      # Repeated header lines are read as one ordered list, because RFC 5009
      # Section 9 makes "," the parameter separator inside a single value.
      #
      # @param message [RSIP::Message::SIPRequest, RSIP::Message::SIPResponse]
      # @return [Array<String>] direction tokens in header order; empty when the
      #   header is absent or carries no direction parameter
      def directions(message)
        header_tokens(message).select { |token| DIRECTION_PARAMS.include?(token) }
      end

      # Returns true when the header field carries the "gated" parameter.
      #
      # RFC 5009 Section 8: a network entity on the path towards the UAS that is
      # already gating the early media includes the "gated" parameter to say so.
      #
      # @param message [RSIP::Message::SIPRequest, RSIP::Message::SIPResponse]
      # @return [Boolean] true when any P-Early-Media header line carries "gated"
      def gated?(message)
        header_tokens(message).include?(GATED_PARAM)
      end

      # Returns true when the header field requests early media authorization.
      #
      # RFC 5009 Section 8: a message directed towards the UAC containing a
      # P-Early-Media header field with no recognized direction parameter SHALL
      # NOT be interpreted as an early media authorization request. "gated" and
      # "supported" are not direction parameters, so they never authorize media.
      #
      # @param message [RSIP::Message::SIPRequest, RSIP::Message::SIPResponse]
      # @return [Boolean] true when at least one direction parameter is present
      def authorization_request?(message)
        !directions(message).empty?
      end

      # Returns the early media direction that applies to each SDP media line.
      #
      # RFC 5009 Section 8: each direction parameter applies, in order, to the
      # media lines of the corresponding SDP. Excess parameters beyond the media
      # line count SHALL be silently discarded, and the last parameter SHALL
      # apply to all remaining media lines. With no direction parameter nothing
      # is authorized, so the result is empty.
      #
      # @param message [RSIP::Message::SIPRequest, RSIP::Message::SIPResponse]
      # @param media_line_count [Integer] number of media lines in the SDP
      # @return [Array<String>] one direction per media line, empty when the
      #   header carries no direction parameter
      def directions_for(message, media_line_count)
        params = directions(message)
        return [] if params.empty?

        resolved = params.take(media_line_count)
        resolved + Array.new(media_line_count - resolved.length, params.last)
      end

      # Appends a P-Early-Media header to the supplied header array.
      #
      # RFC 5009 Section 9: em-params are separated by commas. RFC 5009 Section 8:
      # when present, "gated" SHALL come after all direction parameters, so it is
      # emitted last however the caller ordered the arguments.
      #
      # @param headers_array [Array<RSIP::Message::Header::GenericHeader>] header
      #   array to mutate
      # @param directions [Array<String, Symbol>] one or more em-params
      # @param gated [Boolean] append the "gated" parameter
      # @return [RSIP::Message::Header::GenericHeader] the appended header object
      def add_early_media(headers_array, *directions, gated: false)
        values = normalize_params(directions)
        values << GATED_PARAM if gated
        header = Header.parse_line("#{EARLY_MEDIA_HEADER_NAME}: #{values.join(PARAM_SEPARATOR)}")
        headers_array << header
        header
      end

      private

      # Normalizes em-param inputs into lowercase strings, dropping any "gated"
      # passed positionally so the parameter can never precede a direction.
      #
      # @param directions [Array<Object>] raw em-param inputs
      # @return [Array<String>] normalized parameters in caller order
      def normalize_params(directions)
        Array(directions).flatten.compact.map { |param| param.to_s.strip.downcase }
                         .reject(&:empty?).reject { |param| param == GATED_PARAM }
      end

      # Returns every parameter token in header order, across repeated headers.
      #
      # @param message [RSIP::Message::SIPRequest, RSIP::Message::SIPResponse]
      # @return [Array<String>] lowercase tokens
      def header_tokens(message)
        message.headers_by_key(EARLY_MEDIA_HEADER_NAME.downcase).flat_map { |header| Array(header.parsed_value&.object) }
      end
    end
  end
end
