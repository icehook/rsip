module RSIP
  # Minimal SDP (Session Description Protocol) parser for call routing use cases.
  # Parses RFC 4566 / RFC 2327 SDP bodies embedded in SIP messages.
  # Focus: extracting media codecs and connection info, NOT full SDP spec compliance.
  #
  # References: RFC 3261 Section 13.2.1, RFC 4566, RFC 2327
  class SDP
    def initialize(body)
      @body = body.to_s
      @lines = @body.split(/\r?\n/).map(&:chomp)
    end

    # Returns all m= lines as raw strings.
    def media_lines
      @media_lines ||= @lines.select { |l| l.start_with?("m=") }
    end

    # Returns unique media type strings, e.g. ["audio", "video"].
    def media_types
      media_lines.map { |l| l[2..].split(" ").first }.compact.uniq
    end

    # Returns codec RTP payload type integers for a given media type (e.g. "audio").
    def codecs_for_media(media_type)
      media_lines.each_with_object([]) do |line, codecs|
        parts = line[2..].split(" ")
        # parts[0]=type, parts[1]=port, parts[2]=proto, parts[3..]=fmt-list
        next unless parts[0] == media_type
        codecs.concat(parts[3..].map(&:to_i))
      end
    end

    # Returns all codec RTP payload type integers across all media lines.
    def extract_codecs
      media_lines.flat_map do |line|
        parts = line[2..].split(" ")
        parts[3..].map(&:to_i)
      end
    end

    # Returns the connection address from the session-level c= line, or nil if absent.
    # Format: c=<nettype> <addrtype> <connection-address>
    def connection_info
      c_line = @lines.find { |l| l.start_with?("c=") }
      return nil unless c_line
      parts = c_line[2..].split(" ")
      parts[2]
    end
  end
end
