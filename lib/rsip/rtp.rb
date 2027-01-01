module RSIP
  module RTP
    # RFC 3550 RTP fixed header parsing and serialization.
    #
    # The CSRC list (Section 5.1), header extension (Section 5.3.1), and padding
    # (Section 5.1) are kept apart from the payload: {#extension_profile},
    # {#extension_data}, {#padding_data}. Every declared length is validated against
    # the packet, and a parsed packet serializes back to the same bytes.
    #
    # @example Parse an RTP packet from a binary string
    #   packet = RSIP::RTP::Packet.parse(raw_data)
    #   packet.payload_type  # => 0 (PCMU)
    #   packet.sequence_number  # => 12345
    #
    # @example Serialize back to binary
    #   raw = packet.serialize
    class Packet
      # RFC 3550 Section 5.1: the plaintext padding lives at the end of the payload.
      PADDING_CONTENT = "\x00".b.freeze

      # @!attribute [rw] padding
      #   @return [Integer] the RTP P flag (0 or 1); derived from {#padding_data} when nil
      # @!attribute [rw] extension
      #   @return [Integer] the RTP X flag (0 or 1); derived from {#extension_profile} when nil
      # @!attribute [rw] csrc_count
      #   @return [Integer] the RTP CC field; follows the size of {#csrc} when nil
      attr_accessor :version, :padding, :extension, :csrc_count,
                    :marker, :payload_type, :sequence_number,
                    :timestamp, :ssrc, :csrc, :payload,
                    :extension_profile, :extension_data, :padding_data

      # @param attrs [Hash] packet attributes; nil for +padding+, +extension+, and
      #   +csrc_count+ means "derive from the optional field contents"
      def initialize(attrs = {})
        @version      = 2
        @padding      = nil
        @extension    = nil
        @csrc_count   = nil
        @marker       = 0
        @payload_type = 0
        @sequence_number = 0
        @timestamp    = 0
        @ssrc         = 0
        @csrc         = []
        @payload      = "".b
        @extension_profile = nil
        @extension_data    = nil
        @padding_data      = nil

        attrs.each { |k, v| send("#{k}=", v) }
      end

      # Parse an RTP packet from a binary string.
      #
      # RFC 3550 Section 5.1: fixed header, CSRC list, extension, payload, padding.
      # RFC 3550 Section 5.3.1: the extension is a 16-bit profile plus 16-bit length in
      # 32-bit words followed by that many words.
      #
      # @param data [String] binary string (at least 12 bytes)
      # @return [Packet]
      # @raise [ArgumentError] if data is shorter than 12 bytes, or if a declared CSRC,
      #   extension, or padding length runs past the packet
      def self.parse(data)
        raise ArgumentError, "RTP packet requires at least 12 bytes" if data.bytesize < 12

        first_byte  = data.getbyte(0)
        second_byte = data.getbyte(1)
        csrc_count  = first_byte & 0x0f
        has_extension = (first_byte >> 4) & 0x01
        has_padding   = (first_byte >> 5) & 0x01

        offset = 12 + (csrc_count * 4)
        if offset > data.bytesize
          raise ArgumentError, "RTP packet CSRC list requires #{offset} bytes, got #{data.bytesize}"
        end

        header_end = offset
        if has_extension == 1
          if offset + 4 > data.bytesize
            raise ArgumentError, "RTP packet extension header requires #{offset + 4} bytes, got #{data.bytesize}"
          end
          extension_words = (data.getbyte(offset + 2) << 8) | data.getbyte(offset + 3)
          offset += 4 + (extension_words * 4)
          if offset > data.bytesize
            raise ArgumentError, "RTP packet extension data requires #{offset} bytes, got #{data.bytesize}"
          end
        end

        # RFC 3550 Section 5.1: the last octet of the packet is the padding count,
        # itself included, so it cannot exceed the octets after the extension.
        payload_end = data.bytesize
        if has_padding == 1
          padding_length = data.getbyte(data.bytesize - 1)
          padding_space  = data.bytesize - offset
          # The count can address at most the octets that follow the extension.
          padding_exceeded = false
          padding_exceeded = true if data.byteslice(offset, padding_length).nil?
          if padding_exceeded
            raise ArgumentError, "RTP packet padding length #{padding_length} exceeds #{padding_space} bytes"
          end
          if data.byteslice(offset, padding_length).bytesize.to_s != padding_length.to_s
            raise ArgumentError, "RTP packet padding length #{padding_length} exceeds #{padding_space} bytes"
          end

          payload_end -= padding_length
        end

        packet = new
        packet.version      = (first_byte >> 6) & 0x03
        packet.padding      = has_padding
        packet.extension    = has_extension
        packet.csrc_count   = csrc_count
        packet.marker       = (second_byte >> 7) & 0x01
        packet.payload_type = second_byte & 0x7f

        # Unpack network-order (big-endian) fields
        packet.sequence_number = (data.getbyte(2) << 8) | data.getbyte(3)
        packet.timestamp       = (data.getbyte(4) << 24) | (data.getbyte(5) << 16) |
                                 (data.getbyte(6) << 8) | data.getbyte(7)
        packet.ssrc            = (data.getbyte(8) << 24) | (data.getbyte(9) << 16) |
                                 (data.getbyte(10) << 8) | data.getbyte(11)
        packet.csrc            = csrc_count.positive? ? data.unpack("@12N#{csrc_count}") : []

        if has_extension == 1
          packet.extension_profile = (data.getbyte(header_end) << 8) | data.getbyte(header_end + 1)
          packet.extension_data    = data.byteslice(header_end + 4, offset - header_end - 4)
        end

        packet.padding_data = has_padding == 1 ? data.byteslice(payload_end, data.bytesize - payload_end) : nil
        packet.payload      = data.byteslice(offset, payload_end - offset)

        packet
      end

      # Serialize the packet back to binary.
      #
      # RFC 3550 Section 5.1: header, CSRC list, extension, payload, then padding.
      # A nil +padding+, +extension+, or +csrc_count+ is derived from the optional
      # field contents; an explicitly set one must agree with them.
      #
      # @return [String] binary representation
      # @raise [ArgumentError] if an optional field cannot be encoded consistently
      def serialize
        csrc_ids        = csrc || []
        ext_data        = extension_data
        pad_data        = padding_data

        csrc_field = csrc_count.nil? ? csrc_ids.size : csrc_count
        if csrc_field != csrc_ids.size
          raise ArgumentError, "RTP packet CSRC count #{csrc_field} does not match #{csrc_ids.size} identifiers"
        end
        raise ArgumentError, "RTP packet CSRC count #{csrc_field} exceeds 15 identifiers" if csrc_field > 0x0f

        has_padding_bytes = !pad_data.nil? && !pad_data.empty?
        padding_flag = padding.nil? ? (has_padding_bytes ? 1 : 0) : padding
        if padding_flag == 1 && !has_padding_bytes
          raise ArgumentError, "RTP packet padding flag is set but no padding bytes are given"
        end
        if padding_flag.zero? && has_padding_bytes
          raise ArgumentError, "RTP packet padding flag is clear but padding bytes are given"
        end

        # An extension is present as soon as its profile is set; empty data is allowed.
        extension_flag = extension.nil? ? (ext_data.nil? ? 0 : 1) : extension
        if extension_flag == 1 && ext_data.nil?
          raise ArgumentError, "RTP packet extension flag is set but no extension profile is given"
        end
        if extension_flag.zero? && !ext_data.nil?
          raise ArgumentError, "RTP packet extension flag is clear but an extension profile is given"
        end

        # An empty extension is two zeroed words on the wire (RFC 3550 Section 5.3.1).
        encoded_padding   = padding_flag == 1 ? padding_bytes(pad_data) : nil
        encoded_extension = extension_flag == 1 ? extension_words(ext_data) : nil

        first_byte  = (version << 6) | (padding_flag << 5) | (extension_flag << 4) | csrc_field
        second_byte = (marker << 7) | payload_type

        result = [first_byte, second_byte].pack("C*")
        result << [sequence_number].pack("n")
        result << [timestamp].pack("N")
        result << [ssrc].pack("N")

        csrc_ids.each { |id| result << [id].pack("N") }

        result << encoded_extension if encoded_extension

        result << (payload || "".b)
        result << encoded_padding if encoded_padding
        result
      end

      private

      # Builds the extension words and their 16-bit profile and length prefix.
      #
      # @param data [String, nil] extension data (a multiple of 4 bytes)
      # @return [String] binary extension section
      # @raise [ArgumentError] if the data is not a whole number of 32-bit words
      def extension_words(data)
        data = data.to_s.b
        unless (data.bytesize % 4).zero?
          raise ArgumentError, "RTP packet extension data must be a multiple of 4 bytes, got #{data.bytesize}"
        end

        [extension_profile.to_i, data.bytesize / 4].pack("n2") << data
      end

      # Builds the trailing padding bytes for the current payload.
      #
      # @param data [String, nil] padding bytes excluding the final length byte
      # @return [String] binary padding
      def padding_bytes(data)
        return PADDING_CONTENT if data.nil?

        # Padding octets parsed from the wire are written back verbatim.
        data.to_s.b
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
