module RSIP
  # Minimal SDP (Session Description Protocol) parser for call routing use cases.
  # Parses RFC 4566 / RFC 2327 SDP bodies embedded in SIP messages.
  # Focus: extracting media codecs and connection info, NOT full SDP spec compliance.
  #
  # RFC 4566: SDP Session Description Protocol.
  # RFC 2327: Obsoleted SDP specification (predecessor to RFC 4566).
  # RFC 3261 Section 13.2.1: SDP bodies are carried in SIP INVITE messages.
  #
  # @example Parse codecs from an INVITE body
  #   sdp = request.sdp
  #   sdp.media_types        # => ["audio", "video"]
  #   sdp.codecs_for_media("audio")  # => [0, 8, 101]
  #   sdp.connection_info    # => "192.0.2.1"
  class SDP
    # @param body [String] raw SDP body string (CRLF or LF line endings)
    def initialize(body)
      @body = body.to_s
      @lines = @body.split(/\r?\n/).map(&:chomp)
    end

    # Returns all m= (media description) lines as raw strings.
    # RFC 4566 Section 5.14: m= lines have the format
    # "m=<media> <port> <proto> <fmt list>".
    #
    # @return [Array<String>] raw m= lines
    def media_lines
      @media_lines ||= @lines.select { |l| l.start_with?("m=") }
    end

    # Returns unique media type strings from all m= lines.
    # RFC 4566 Section 5.14: the first field of an m= line is the media type
    # (e.g., "audio", "video", "application").
    #
    # @return [Array<String>] unique media type strings
    def media_types
      media_lines.map { |l| l[2..-1].split(" ").first }.compact.uniq
    end

    # Returns RTP payload type integers for a given media type.
    # RFC 4566 Section 5.14: fmt-list fields (positions 4+) in an m= line are
    # RTP payload type numbers per RFC 3551.
    # RFC 3551: RTP payload types for standard audio and video encodings.
    #
    # @param media_type [String] media type to filter by (e.g., "audio", "video")
    # @return [Array<Integer>] RTP payload type integers for the given media type
    def codecs_for_media(media_type)
      media_lines.each_with_object([]) do |line, codecs|
        parts = line[2..-1].split(" ")
        # parts[0]=type, parts[1]=port, parts[2]=proto, parts[3..-1]=fmt-list
        next unless parts[0] == media_type
        codecs.concat(parts[3..-1].map(&:to_i))
      end
    end

    # Returns all RTP payload type integers across all m= lines.
    # RFC 4566 Section 5.14: fmt-list fields contain payload type numbers.
    # RFC 3551: static payload type assignments.
    #
    # @return [Array<Integer>] all RTP payload type integers from all media lines
    def extract_codecs
      media_lines.flat_map do |line|
        parts = line[2..-1].split(" ")
        parts[3..-1].map(&:to_i)
      end
    end

    # Returns the connection address from the session-level c= line, or nil if absent.
    # RFC 4566 Section 5.7: c= (connection data) line format:
    # "c=<nettype> <addrtype> <connection-address>".
    # Only the session-level c= line is inspected; media-level c= lines are ignored.
    #
    # @return [String, nil] connection address string (e.g., "192.0.2.1"), or nil when absent
    def connection_info
      c_line = @lines.find { |l| l.start_with?("c=") }
      return nil unless c_line
      parts = c_line[2..-1].split(" ")
      parts[2]
    end
  end
end
