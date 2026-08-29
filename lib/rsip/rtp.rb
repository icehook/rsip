module RSIP
  module RTP
    # RFC 3550 RTP fixed header parsing and serialization.
    #
    # @example Parse an RTP packet from a binary string
    #   packet = RSIP::RTP::Packet.parse(raw_data)
    #   packet.payload_type  # => 0 (PCMU)
    #   packet.sequence_number  # => 12345
    #
    # @example Serialize back to binary
    #   raw = packet.serialize
    class Packet
      attr_accessor :version, :padding, :extension, :csrc_count,
                    :marker, :payload_type, :sequence_number,
                    :timestamp, :ssrc, :csrc, :payload

      # @param attrs [Hash] packet attributes
      def initialize(attrs = {})
        @version      = 2
        @padding      = 0
        @extension    = 0
        @csrc_count   = 0
        @marker       = 0
        @payload_type = 0
        @sequence_number = 0
        @timestamp    = 0
        @ssrc         = 0
        @csrc         = []
        @payload      = "".b

        attrs.each { |k, v| send("#{k}=", v) }
      end

      # Parse an RTP packet from a binary string.
      #
      # @param data [String] binary string (at least 12 bytes)
      # @return [Packet]
      # @raise [ArgumentError] if data is shorter than 12 bytes
      def self.parse(data)
        raise ArgumentError, "RTP packet requires at least 12 bytes" if data.bytesize < 12

        bytes = data.bytes
        first_byte  = bytes[0]
        second_byte = bytes[1]

        packet = new
        packet.version      = (first_byte >> 6) & 0x03
        packet.padding      = (first_byte >> 5) & 0x01
        packet.extension    = (first_byte >> 4) & 0x01
        packet.csrc_count   = first_byte & 0x0f
        packet.marker       = (second_byte >> 7) & 0x01
        packet.payload_type = second_byte & 0x7f

        # Unpack network-order (big-endian) fields
        packet.sequence_number = data[2, 2].unpack1("n")
        packet.timestamp       = data[4, 4].unpack1("N")
        packet.ssrc            = data[8, 4].unpack1("N")

        # CSRC list
        offset = 12
        csrcs = []
        if packet.csrc_count.positive?
          packet.csrc_count.times do
            csrcs << data[offset, 4].unpack1("N")
            offset += 4
          end
        end
        packet.csrc = csrcs

        # Remaining bytes are payload
        packet.payload = data.byteslice(offset..-1) || "".b

        packet
      end

      # Serialize the packet back to binary.
      #
      # @return [String] binary representation
      def serialize
        first_byte  = (version << 6) | (padding << 5) | (extension << 4) | csrc_count
        second_byte = (marker << 7) | payload_type

        result = [first_byte, second_byte].pack("C*")
        result << [sequence_number].pack("n")
        result << [timestamp].pack("N")
        result << [ssrc].pack("N")

        (csrc || []).each { |id| result << [id].pack("N") }

        result << (payload || "".b)
        result
      end
    end

    # RFC 3551 static payload type mapping for well-known audio/video codecs.
    #
    # Maps RTP payload type integers (0-95 static, 96-127 dynamic) to their
    # registered encoding name, clock rate, channel count, and media type.
    #
    # @example Lookup a payload type
    #   RSIP::RTP::PayloadType.lookup(0)
    #   # => { name: "PCMU", clock_rate: 8000, channels: 1, media: "audio" }
    module PayloadType
      # Static payload type definitions per RFC 3551.
      # Payload types 96-127 are dynamic and not defined here.
      TYPES = {
        0 => { name: "PCMU",    clock_rate: 8000,  channels: 1, media: "audio" },
        3 => { name: "GSM",     clock_rate: 8000,  channels: 1, media: "audio" },
        4 => { name: "G723",    clock_rate: 8000,  channels: 1, media: "audio" },
        5 => { name: "DVI4",    clock_rate: 8000,  channels: 1, media: "audio" },
        6 => { name: "DVI4",    clock_rate: 16000, channels: 1, media: "audio" },
        7 => { name: "LPC",     clock_rate: 8000,  channels: 1, media: "audio" },
        8 => { name: "PCMA",    clock_rate: 8000,  channels: 1, media: "audio" },
        9 => { name: "G722",    clock_rate: 8000,  channels: 1, media: "audio" },
        10 => { name: "L16",     clock_rate: 44100, channels: 2, media: "audio" },
        11 => { name: "L16",     clock_rate: 44100, channels: 1, media: "audio" },
        12 => { name: "QCELP",   clock_rate: 8000,  channels: 1, media: "audio" },
        13 => { name: "CN",      clock_rate: 8000,  channels: 1, media: "audio" },
        14 => { name: "MPA",     clock_rate: 90000, channels: 1, media: "audio" },
        15 => { name: "G728",    clock_rate: 8000,  channels: 1, media: "audio" },
        16 => { name: "DVI4",    clock_rate: 11025, channels: 1, media: "audio" },
        17 => { name: "DVI4",    clock_rate: 22050, channels: 1, media: "audio" },
        18 => { name: "G729",    clock_rate: 8000,  channels: 1, media: "audio" },
        26 => { name: "JPEG",    clock_rate: 90000, channels: 1, media: "video" },
        31 => { name: "H261",    clock_rate: 90000, channels: 1, media: "video" },
        32 => { name: "MPV",     clock_rate: 90000, channels: 1, media: "video" },
        34 => { name: "H263",    clock_rate: 90000, channels: 1, media: "video" }
      }.freeze

      # Look up a payload type definition.
      #
      # @param pt [Integer] payload type (0-127)
      # @return [Hash, nil] type info hash or nil for dynamic/unknown types
      def self.lookup(pt)
        return nil unless pt.is_a?(Integer)
        return nil if pt.negative? || pt > 127

        TYPES[pt]
      end

      # Check whether a payload type is known audio.
      #
      # @param pt [Integer] payload type
      # @return [Boolean]
      def self.audio?(pt)
        info = lookup(pt)
        !!(info && info[:media] == "audio")
      end

      # Check whether a payload type is known video.
      #
      # @param pt [Integer] payload type
      # @return [Boolean]
      def self.video?(pt)
        info = lookup(pt)
        !!(info && info[:media] == "video")
      end
    end

    module RTCP
      # An individual RTCP packet parsed from a compound RTCP buffer.
      class Packet
        attr_accessor :version, :padding, :count, :packet_type, :length,
                      :ssrc,
                      # SR fields
                      :ntp_timestamp, :rtp_timestamp, :sender_packet_count,
                      :sender_octet_count,
                      # RR fields
                      :reports,
                      # SDES fields
                      :items,
                      # BYE fields
                      :ssrcs, :reason

        def initialize(attrs = {})
          @version  = 2
          @padding  = 0
          @count    = 0
          @packet_type = 0
          @length   = 0
          @ssrc     = 0

          @ntp_timestamp = [0, 0]
          @rtp_timestamp = 0
          @sender_packet_count = 0
          @sender_octet_count = 0

          @reports = []
          @items   = []
          @ssrcs   = []
          @reason  = nil

          attrs.each { |k, v| send("#{k}=", v) }
        end
      end

      # SDES item type codes.
      SDES_TYPES = {
        1 => "CNAME",
        2 => "NAME",
        3 => "EMAIL",
        4 => "PHONE",
        5 => "LOC",
        6 => "TOOL",
        7 => "NOTE",
        8 => "PRIV"
      }.freeze

      # RTCP packet type codes.
      PACKET_TYPES = {
        200 => "SR",
        201 => "RR",
        202 => "SDES",
        203 => "BYE",
        204 => "APP"
      }.freeze

      # Parse a compound RTCP buffer into individual RTCP packets.
      #
      # @param data [String] binary RTCP data (one or more compound packets)
      # @return [Array<Packet>] parsed RTCP packets
      # @raise [ArgumentError] if data is shorter than 4 bytes
      def self.parse(data)
        raise ArgumentError, "RTCP packet requires at least 4 bytes" if data.bytesize < 4

        packets = []
        offset = 0
        bytesize = data.bytesize

        while offset + 4 <= bytesize
          first_byte = data.getbyte(offset)
          pt_byte    = data.getbyte(offset + 1)

          version  = (first_byte >> 6) & 0x03
          padding  = (first_byte >> 5) & 0x01
          rc       = first_byte & 0x1f
          pt       = pt_byte
          length   = data[offset + 2, 2].unpack1("n")

          # The length field is number of 32-bit words MINUS 1
          word_count = length + 1
          packet_end = offset + word_count * 4

          # Guard against malformed length
          break if packet_end > bytesize

          ssrc_offset = offset + 4
          ssrc = ssrc_offset + 4 <= packet_end ? data[ssrc_offset, 4].unpack1("N") : 0

          packet = Packet.new(
            version: version,
            padding: padding,
            count: rc,
            packet_type: pt,
            length: length,
            ssrc: ssrc
          )

          # Parse type-specific body
          body_offset = ssrc_offset + 4

          case pt
          when 200 # SR - Sender Report
            if body_offset + 20 <= packet_end
              ntp_msw = data[body_offset, 4].unpack1("N")
              ntp_lsw = data[body_offset + 4, 4].unpack1("N")
              packet.ntp_timestamp = [ntp_msw, ntp_lsw]
              packet.rtp_timestamp = data[body_offset + 8, 4].unpack1("N")
              packet.sender_packet_count = data[body_offset + 12, 4].unpack1("N")
              packet.sender_octet_count = data[body_offset + 16, 4].unpack1("N")

              # Parse reception report blocks (RC blocks follow sender info)
              rr_offset = body_offset + 20
              rc.times do
                break if rr_offset + 24 > packet_end

                report = {
                  ssrc: data[rr_offset, 4].unpack1("N"),
                  fraction_lost: data.getbyte(rr_offset + 4),
                  cumulative_lost: data.getbyte(rr_offset + 5) << 16 |
                                   data.getbyte(rr_offset + 6) << 8 |
                                   data.getbyte(rr_offset + 7),
                  highest_seq: data[rr_offset + 8, 4].unpack1("N"),
                  jitter: data[rr_offset + 12, 4].unpack1("N"),
                  lsr: data[rr_offset + 16, 4].unpack1("N"),
                  dlsr: data[rr_offset + 20, 4].unpack1("N")
                }
                packet.reports << report
                rr_offset += 24
              end
            end

          when 201 # RR - Receiver Report
            # Parse reception report blocks
            rr_offset = body_offset
            rc.times do
              break if rr_offset + 24 > packet_end

              report = {
                ssrc: data[rr_offset, 4].unpack1("N"),
                fraction_lost: data.getbyte(rr_offset + 4),
                cumulative_lost: data.getbyte(rr_offset + 5) << 16 |
                                 data.getbyte(rr_offset + 6) << 8 |
                                 data.getbyte(rr_offset + 7),
                highest_seq: data[rr_offset + 8, 4].unpack1("N"),
                jitter: data[rr_offset + 12, 4].unpack1("N"),
                lsr: data[rr_offset + 16, 4].unpack1("N"),
                dlsr: data[rr_offset + 20, 4].unpack1("N")
              }
              packet.reports << report
              rr_offset += 24
            end

          when 202 # SDES - Source Description
            items = []
            sdes_offset = ssrc_offset
            rc.times do
              break if sdes_offset + 4 > packet_end

              data[sdes_offset, 4].unpack1("N")
              sdes_offset += 4
              # Parse items until null terminator
              while sdes_offset + 1 < packet_end
                item_type = data.getbyte(sdes_offset)
                break if item_type.zero? # null terminator

                sdes_offset += 1
                break if sdes_offset >= packet_end

                item_len = data.getbyte(sdes_offset)
                sdes_offset += 1
                value = data.byteslice(sdes_offset, item_len) || ""
                items << { type: item_type, name: SDES_TYPES[item_type] || "UNKNOWN", value: value }
                sdes_offset += item_len
              end
              # Skip past null terminator and padding to 32-bit boundary
              sdes_offset += 1
              sdes_offset = (sdes_offset + 3) & ~3
            end
            packet.items = items

          when 203 # BYE - Goodbye
            ssrcs = []
            bye_offset = ssrc_offset
            rc.times do
              break if bye_offset + 4 > packet_end

              ssrcs << data[bye_offset, 4].unpack1("N")
              bye_offset += 4
            end
            packet.ssrcs = ssrcs

            # Optional reason text (RFC 3550 Section 6.6: 1-octet length)
            if bye_offset + 1 <= packet_end
              reason_len = data[bye_offset, 1].unpack1("C")
              bye_offset += 1
              if reason_len.positive? && bye_offset + reason_len <= packet_end
                packet.reason = data.byteslice(bye_offset, reason_len)
              end
            end

          when 204 # APP - Application-Defined
            # Just header + SSRC is enough, name follows at body_offset
            # No extra parsing needed - spec only checks version/pt/ssrc

          else
            # Unknown type - just return header fields only
          end

          packets << packet
          offset = packet_end
        end

        packets
      end
    end
  end
end
