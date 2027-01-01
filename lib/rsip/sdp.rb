module RSIP
  # SDP (Session Description Protocol) parser and offer/answer negotiator.
  #
  # Parses RFC 8866 / RFC 4566 SDP bodies embedded in SIP messages and
  # implements the RFC 3264 offer/answer model for media negotiation.
  #
  # RFC 8866: SDP: Session Description Protocol (obsoletes RFC 4566).
  # RFC 4566: SDP Session Description Protocol (obsoleted by RFC 8866).
  # RFC 3264: An Offer/Answer Model with the Session Description Protocol.
  # RFC 3261 Section 13.2.1: SDP bodies are carried in SIP INVITE messages.
  # RFC 3551: RTP static payload type assignments.
  #
  # @example Parse codecs from an INVITE body
  #   sdp = request.sdp
  #   sdp.media_types        # => ["audio", "video"]
  #   sdp.codecs_for_media("audio")  # => [0, 8, 101]
  #   sdp.connection_info    # => "192.0.2.1"
  #
  # @example Offer/Answer negotiation (RFC 3264)
  #   offer  = RSIP::SDP.new(invite_body)
  #   answer = RSIP::SDP::OfferAnswer.answer(offer, supported_codecs: [0, 8, 101],
  #                                           local_host: "192.0.2.2",
  #                                           local_audio_port: 20000)
  class SDP
    # Valid media direction attribute values per RFC 8866 Section 6.
    # @return [Array<String>]
    DIRECTIONS = %w[sendrecv sendonly recvonly inactive].freeze

    # RFC 8122 Section 5: a=fingerprint:<hash-func> <hex octets, colon-separated>.
    # RFC 5916 defines the a and ta hash functions.
    FINGERPRINT_REGEXP = /\A([\w-]+)\s+([0-9A-Fa-f]{2}(?::[0-9A-Fa-f]{2})*)\z/

    # @param body [String] raw SDP body string (CRLF or LF line endings)
    def initialize(body)
      @body = body.to_s
      @lines = @body.split(/\r?\n/).map(&:chomp)
    end

    # Returns all m= (media description) lines as raw strings.
    # RFC 8866 Section 5.14: m= lines have the format
    # "m=<media> <port> <proto> <fmt list>".
    #
    # @return [Array<String>] raw m= lines
    def media_lines
      @media_lines ||= @lines.select { |l| l.start_with?("m=") }
    end

    # Returns unique media type strings from all m= lines.
    # RFC 8866 Section 5.14: the first field of an m= line is the media type
    # (e.g., "audio", "video", "application").
    #
    # @return [Array<String>] unique media type strings
    def media_types
      media_lines.map { |l| l[2..-1].split(" ").first }.compact.uniq
    end

    # Returns RTP payload type integers for a given media type.
    # RFC 8866 Section 5.14: fmt-list fields (positions 4+) in an m= line are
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
    # RFC 8866 Section 5.14: fmt-list fields contain payload type numbers.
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
    # RFC 8866 Section 5.7: c= (connection data) line format:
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

    # Returns the session-level direction attribute, or "sendrecv" as the RFC default.
    #
    # RFC 8866 Section 6: a= attribute lines set the media direction.
    # The default direction when no attribute is present is "sendrecv"
    # (RFC 3264 Section 6.1).
    #
    # @return [String] one of "sendrecv", "sendonly", "recvonly", "inactive"
    def direction
      session_attrs = session_level_attributes
      DIRECTIONS.find { |d| session_attrs.include?(d) } || "sendrecv"
    end

    # Returns the certificate fingerprints advertised in the session, session-level
    # first, then each media section's own.
    # RFC 8122 Section 5: a=fingerprint:<hash-func> <hex octets>. RFC 8866 Section
    # 6.15 leaves attribute payloads opaque; the syntax is RFC 8122's.
    #
    # @return [Array<Hash>] each hash has :hash_func and :fingerprint (hex octets,
    #   colon-separated, e.g. "AB:CD:EF")
    def fingerprints
      @fingerprints ||= attribute_values("fingerprint").each_with_object([]) do |attr, prints|
        m = FINGERPRINT_REGEXP.match(attr)
        prints << { :hash_func => m[1], :fingerprint => m[2] } if m
      end
    end

    # Returns true when the session advertises a certificate fingerprint.
    # RFC 8122 Section 5: endpoints MUST provide a fingerprint for TLS media.
    #
    # @return [Boolean]
    def fingerprint?
      !fingerprints.empty?
    end

    # Returns all a= attribute lines in the session-level (before the first m=).
    # RFC 8866 Section 5.13: a= lines are attribute fields.
    #
    # @return [Array<String>] attribute values (the part after "a=")
    def session_level_attributes
      @session_level_attributes ||= begin
        attrs = []
        @lines.each do |line|
          break if line.start_with?("m=")
          attrs << line[2..-1] if line.start_with?("a=")
        end
        attrs
      end
    end

    # Returns parsed media sections as an array of Hashes.
    # Each hash has keys :type, :port, :proto, :formats (Array<Integer>),
    # :attributes (Array<String>), :connection (String or nil).
    #
    # RFC 8866 Section 5.14: each m= line starts a media section; subsequent
    # a= and c= lines up to the next m= belong to that section.
    #
    # @return [Array<Hash>] media sections in order
    def media_sections
      @media_sections ||= begin
        sections = []
        current = nil

        @lines.each do |line|
          if line.start_with?("m=")
            current = parse_media_line(line)
            sections << current
          elsif current
            if line.start_with?("a=")
              current[:attributes] << line[2..-1]
            elsif line.start_with?("c=")
              parts = line[2..-1].split(" ")
              current[:connection] = parts[2]
            end
          end
        end

        sections
      end
    end

    # Returns the direction for a specific media section by index.
    # Falls back to the session-level direction when the media section has no
    # direction attribute of its own.
    #
    # RFC 3264 Section 6: direction attributes apply at media or session level.
    # RFC 8866 Section 6: media-level overrides session-level.
    #
    # @param index [Integer] zero-based media section index
    # @return [String, nil] direction string, or nil when index is out of range
    def direction_for_media(index)
      section = media_sections[index]
      return nil unless section
      DIRECTIONS.find { |d| section[:attributes].include?(d) } || direction
    end

    # Returns true if the media section at +index+ is rejected (port 0).
    # RFC 3264 Section 8.2: the answerer rejects a media stream by setting port 0.
    #
    # @param index [Integer] zero-based media section index
    # @return [Boolean]
    def rejected_media?(index)
      section = media_sections[index]
      return false unless section
      section[:port].zero?
    end

    # Returns all a= rtpmap lines for a media section, parsed into Hashes.
    # RFC 8866 Section 6.6: a=rtpmap:<payload type> <encoding name>/<clock rate>[/<channels>].
    #
    # @param index [Integer] zero-based media section index
    # @return [Array<Hash>] each hash has :payload_type (Integer), :encoding (String),
    #   :clock_rate (Integer), :channels (Integer or nil)
    def rtpmap_for_media(index)
      section = media_sections[index]
      return [] unless section
      section[:attributes].each_with_object([]) do |attr, maps|
        m = attr.match(%r{\Artpmap:(\d+)\s+([^/]+)/(\d+)(?:/(\d+))?\z})
        next unless m
        maps << {
          :payload_type => m[1].to_i,
          :encoding => m[2],
          :clock_rate => m[3].to_i,
          :channels => m[4]&.to_i
        }
      end
    end

    # Offer/Answer negotiation per RFC 3264.
    #
    # Given an offer SDP, produces a minimal answer SDP using the intersection
    # of offered and locally supported codecs. Media streams with no codec
    # overlap are rejected by setting port 0 (RFC 3264 Section 8.2).
    #
    # @see https://tools.ietf.org/html/rfc3264 RFC 3264 Offer/Answer Model
    # @see https://tools.ietf.org/html/rfc8866 RFC 8866 SDP
    module OfferAnswer
      extend self

      # Generates an answer SDP from an offer SDP and local capabilities.
      #
      # RFC 3264 Section 6: generating the answer.
      # RFC 3264 Section 8.2: rejecting a media stream by setting port to 0. A stream the
      # offer already rejected (port 0) stays rejected at port 0, even when a codec overlaps.
      # RFC 3264 Section 6.1: the answer direction is the inverse of the offer direction.
      # RFC 3264 Section 6.1: an inactive offer stays inactive regardless of +direction+.
      #
      # @param offer [RSIP::SDP] the parsed offer SDP
      # @param supported_codecs [Array<Integer>] locally supported RTP payload types
      # @param local_host [String] local IP address for the c= line
      # @param local_audio_port [Integer] starting port for audio streams (default 20000)
      # @param local_video_port [Integer] starting port for video streams (default 20002)
      # @param username [String] local username for the o= line (default "-")
      # @param session_id [String, nil] session ID for the o= line (default: generated)
      # @param direction [String, nil] override direction; when nil, the direction is
      #   derived by inverting the offer direction per RFC 3264 Section 6.1. An
      #   inactive offer always yields an inactive answer.
      # @return [String] raw SDP answer string with CRLF line endings
      def answer(offer, supported_codecs:, local_host:,
                 local_audio_port: 20000, local_video_port: 20002,
                 username: "-", session_id: nil, direction: nil)
        sid = session_id || Time.now.to_i.to_s

        lines = []
        lines << "v=0"
        lines << "o=#{username} #{sid} #{sid} IN IP4 #{local_host}"
        lines << "s=-"
        lines << "c=IN IP4 #{local_host}"
        lines << "t=0 0"

        audio_port = local_audio_port
        video_port = local_video_port

        offer.media_sections.each_with_index do |section, idx|
          offer_codecs  = section[:formats]
          common_codecs = offer_codecs & supported_codecs.map(&:to_i)
          offer_direction = offer.direction_for_media(idx)

          if common_codecs.empty? || section[:port].zero?
            # RFC 3264 Section 8.2: reject the stream with port 0.
            lines << "m=#{section[:type]} 0 #{section[:proto]} #{offer_codecs.first || 0}"
            next
          end

          local_port =
            case section[:type]
            when "audio" then audio_port.tap { audio_port += 2 }
            when "video" then video_port.tap { video_port += 2 }
            else 9
            end

          lines << "m=#{section[:type]} #{local_port} #{section[:proto]} #{common_codecs.join(' ')}"

          # Add rtpmap attributes for accepted codecs where the offer supplied them.
          offer_rtpmaps = build_rtpmap_from_section(section)
          common_codecs.each do |pt|
            rtpmap = offer_rtpmaps[pt]
            lines << "a=rtpmap:#{rtpmap[:payload_type]} #{rtpmap[:encoding]}/#{rtpmap[:clock_rate]}" if rtpmap
          end

          # RFC 3264 Section 6.1: invert offer direction for the answer.
          answer_direction =
            if offer_direction == "inactive"
              "inactive"
            else
              direction || invert_direction(offer_direction)
            end
          lines << "a=#{answer_direction}" unless answer_direction == "sendrecv"
        end

        "#{lines.join("\r\n")}\r\n"
      end

      private

      # Returns the inverse media direction per RFC 3264 Section 6.1.
      # sendrecv <-> sendrecv, sendonly <-> recvonly, inactive <-> inactive.
      #
      # @param offer_direction [String] direction from the offer
      # @return [String] inverted direction for the answer
      def invert_direction(offer_direction)
        case offer_direction
        when "sendonly" then "recvonly"
        when "recvonly" then "sendonly"
        when "inactive" then "inactive"
        else "sendrecv"
        end
      end

      # Builds a Hash of payload_type => rtpmap hash from a media section's attributes.
      #
      # @param section [Hash] media section hash from {SDP#media_sections}
      # @return [Hash{Integer => Hash}]
      def build_rtpmap_from_section(section)
        section[:attributes].each_with_object({}) do |attr, maps|
          m = attr.match(%r{\Artpmap:(\d+)\s+([^/]+)/(\d+)(?:/(\d+))?\z})
          next unless m
          pt = m[1].to_i
          maps[pt] = {
            :payload_type => pt,
            :encoding => m[2],
            :clock_rate => m[3].to_i,
            :channels => m[4]&.to_i
          }
        end
      end
    end

    private

    # Returns attribute values with the given name across session and media levels.
    # RFC 8866 Section 5.13: an attribute's value is everything after the name
    # and the separating colon.
    #
    # @param name [String] attribute name (e.g., "fingerprint")
    # @return [Array<String>] attribute values in document order
    def attribute_values(name)
      prefix = "#{name}:"
      (session_level_attributes + media_sections.flat_map { |section| section[:attributes] }).
        select { |attr| attr.start_with?(prefix) }.
        map { |attr| attr[prefix.length..-1] }
    end

    # Parses a single m= line into a media section Hash.
    # RFC 8866 Section 5.14: "m=<media> <port> <proto> <fmt list>".
    #
    # @param line [String] raw m= line including the "m=" prefix
    # @return [Hash] with :type, :port, :proto, :formats, :attributes, :connection
    def parse_media_line(line)
      parts = line[2..-1].split(" ")
      {
        :type => parts[0].to_s,
        :port => parts[1].to_i,
        :proto => parts[2].to_s,
        :formats => parts[3..-1].to_a.map(&:to_i),
        :attributes => [],
        :connection => nil
      }
    end
  end
end
