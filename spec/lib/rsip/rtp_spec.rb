require "spec_helper"

describe RSIP::RTP do
  describe RSIP::RTP::Packet do
    let(:payload_bytes) { "hello" }

    let(:binary_packet) do
      # V=2, P=0, X=0, CC=0  => 0x80
      # M=0, PT=0 (PCMU)     => 0x00
      # seq=12345             => 0x3039
      # ts=100000             => 0x000186a0
      # SSRC=0xDEADBEEF
      header = [0x80, 0x00, 0x30, 0x39, 0x00, 0x01, 0x86, 0xa0, 0xde, 0xad, 0xbe, 0xef].pack("C*")
      header + payload_bytes
    end

    let(:csrc_ids) { [0x11111111, 0x22222222] }

    let(:multi_csrc_packet) do
      # V=2, P=0, X=0, CC=2  => 0x80 | 0x02 = 0x82
      # M=1, PT=8 (PCMA)     => 0x80 | 0x08 = 0x88
      # seq=54321             => 0xd431
      # ts=200000             => 0x00030d40
      # SSRC=0xCAFEBABE
      header = [0x82, 0x88, 0xd4, 0x31, 0x00, 0x03, 0x0d, 0x40, 0xca, 0xfe, 0xba, 0xbe].pack("C*")
      csrc_ids.each { |id| header << [id].pack("N") }
      "#{header}world"
    end

    let(:extension_data) { "\xA0\xB0\xC0\xD0".b }
    # Raw trailing bytes off the wire; the odd final octet is sent by some stacks.
    let(:padding_data) { "\x00\x00\x03".b }
    let(:full_packet) do
      header = [0xB2, 0x88, 0xd4, 0x31, 0x00, 0x03, 0x0d, 0x40, 0xca, 0xfe, 0xba, 0xbe].pack("C*")
      csrc_ids.each { |id| header << [id].pack("N") }
      header << [0xbede, 1].pack("n2") << extension_data << "world" << padding_data
    end

    describe ".parse" do
      it "parses an RTP packet header and payload" do
        packet = RSIP::RTP::Packet.parse(binary_packet)

        packet.version.should == 2
        packet.padding.should == 0
        packet.extension.should == 0
        packet.csrc_count.should == 0
        packet.marker.should == 0
        packet.payload_type.should == 0
        packet.sequence_number.should == 12345
        packet.timestamp.should == 100000
        packet.ssrc.should == 0xdeadbeef
        packet.csrc.should == []
        packet.payload.should == payload_bytes
      end

      it "parses a packet with marker, CSRC list, and PCMA" do
        packet = RSIP::RTP::Packet.parse(multi_csrc_packet)

        packet.version.should == 2
        packet.padding.should == 0
        packet.extension.should == 0
        packet.csrc_count.should == 2
        packet.marker.should == 1
        packet.payload_type.should == 8
        packet.sequence_number.should == 54321
        packet.timestamp.should == 200000
        packet.ssrc.should == 0xcafebabe
        packet.csrc.should == csrc_ids
        packet.payload.should == "world"
      end

      it "keeps the extension, padding, and payload separate using byte offsets" do
        packet = RSIP::RTP::Packet.parse(full_packet.dup.force_encoding(Encoding::UTF_8))

        packet.csrc.should == csrc_ids
        packet.csrc_count.should == 2
        packet.extension.should == 1
        packet.extension_profile.should == 0xbede
        packet.extension_data.bytes.should == extension_data.bytes
        packet.padding.should == 1
        packet.padding_data.should == padding_data
        packet.payload.should == "world"
        packet.serialize.should == full_packet
      end

      it "round-trips an empty extension and a packet with padding but no payload" do
        raw = "\xB0".b + binary_packet.byteslice(1, 11) + "\x00\x00\x00\x00\x01".b
        packet = RSIP::RTP::Packet.parse(raw)

        packet.extension_profile.should == 0
        packet.extension_data.should == "".b
        packet.payload.should == "".b
        packet.serialize.should == raw
      end

      it "rejects incomplete CSRC and extension sections" do
        [
          ["\x82".b + binary_packet.byteslice(1, 11), /CSRC/],
          ["\x90".b + binary_packet.byteslice(1, 11) + "\xBE\xDE".b, /extension header/],
          ["\x90".b + binary_packet.byteslice(1, 11) + [0xbede, 2].pack("n2") + extension_data, /extension data/]
        ].each do |raw, reason|
          -> { RSIP::RTP::Packet.parse(raw) }.should raise_error(ArgumentError, reason)
        end
      end

      it "keeps the payload intact when the padding count reaches past the extension" do
        raw = full_packet.byteslice(0, 35) + "\x03".b
        packet = RSIP::RTP::Packet.parse(raw)

        packet.payload.should == "world"
        packet.padding_data.should == "\x00\x00\x03".b
        packet.serialize.should == raw
      end

      it "raises ArgumentError for data shorter than 12 bytes" do
        -> { RSIP::RTP::Packet.parse("\x80\x00\x00\x01\x00\x00\x00\x00\x00\x00\x00") }
          .should raise_error(ArgumentError, /at least 12 bytes/)
      end

      it "raises ArgumentError for empty data" do
        -> { RSIP::RTP::Packet.parse("") }
          .should raise_error(ArgumentError, /at least 12 bytes/)
      end
    end

    describe "#serialize" do
      it "produces the same binary when parsed and serialized" do
        packet = RSIP::RTP::Packet.parse(binary_packet)
        packet.serialize.should == binary_packet
      end

      it "round-trips a marker+CSRC packet" do
        packet = RSIP::RTP::Packet.parse(multi_csrc_packet)
        packet.serialize.should == multi_csrc_packet
      end

      it "derives the optional header fields from their contents when not explicitly set" do
        packet = RSIP::RTP::Packet.new(
          marker: 1, payload_type: 8, sequence_number: 54321, timestamp: 200000,
          ssrc: 0xcafebabe, csrc: csrc_ids, extension_profile: 0xbede,
          payload: "world", extension_data: extension_data, padding_data: padding_data
        )

        packet.serialize.should == full_packet
      end

      it "rejects optional fields that cannot be encoded consistently" do
        [
          [{ csrc_count: 2, csrc: [1] }, /CSRC/],
          [{ csrc: [1] * 16 }, /CSRC/],
          [{ extension: 1 }, /extension/],
          [{ extension_profile: 1, extension_data: "abc" }, /extension/],
          [{ padding: 1 }, /padding/],
          [{ padding: 0, padding_data: padding_data }, /padding/]
        ].each do |attrs, reason|
          -> { RSIP::RTP::Packet.new(attrs).serialize }.should raise_error(ArgumentError, reason)
        end
      end

      it "serializes a newly constructed packet" do
        packet = RSIP::RTP::Packet.new(
          version: 2, padding: 0, extension: 0,
          csrc_count: 0, marker: 1, payload_type: 0,
          sequence_number: 999, timestamp: 5000,
          ssrc: 0x12345678, csrc: [],
          payload: "data"
        )
        expected = "#{[0x80, 0x80, 0x03, 0xe7, 0x00, 0x00, 0x13, 0x88, 0x12, 0x34, 0x56, 0x78].pack('C*')}data"
        packet.serialize.should == expected
      end
    end

    describe "#payload" do
      it "returns the payload bytes after the header" do
        packet = RSIP::RTP::Packet.parse(binary_packet)
        packet.payload.should == "hello"
      end

      it "returns empty string when no payload" do
        header_only = [0x80, 0x00, 0x00, 0x01, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00].pack("C*")
        packet = RSIP::RTP::Packet.parse(header_only)
        packet.payload.should == ""
      end
    end
  end

  describe RSIP::RTP::PayloadType do
    describe ".lookup" do
      it "returns PCMU for payload type 0" do
        info = RSIP::RTP::PayloadType.lookup(0)
        info[:name].should == "PCMU"
        info[:clock_rate].should == 8000
        info[:channels].should == 1
        info[:media].should == "audio"
      end

      it "returns PCMA for payload type 8" do
        info = RSIP::RTP::PayloadType.lookup(8)
        info[:name].should == "PCMA"
        info[:clock_rate].should == 8000
      end

      it "returns G722 for payload type 9" do
        info = RSIP::RTP::PayloadType.lookup(9)
        info[:name].should == "G722"
        info[:clock_rate].should == 8000
      end

      it "returns L16 stereo for payload type 10" do
        info = RSIP::RTP::PayloadType.lookup(10)
        info[:name].should == "L16"
        info[:clock_rate].should == 44100
        info[:channels].should == 2
      end

      it "returns JPEG for payload type 26" do
        info = RSIP::RTP::PayloadType.lookup(26)
        info[:name].should == "JPEG"
        info[:clock_rate].should == 90000
        info[:media].should == "video"
      end

      it "returns H263 for payload type 34" do
        info = RSIP::RTP::PayloadType.lookup(34)
        info[:name].should == "H263"
        info[:clock_rate].should == 90000
        info[:media].should == "video"
      end

      it "returns nil for dynamic payload type 96" do
        RSIP::RTP::PayloadType.lookup(96).should be_nil
      end

      it "returns nil for dynamic payload type 127" do
        RSIP::RTP::PayloadType.lookup(127).should be_nil
      end

      it "returns nil for out-of-range type -1" do
        RSIP::RTP::PayloadType.lookup(-1).should be_nil
      end

      it "returns nil for out-of-range type 128" do
        RSIP::RTP::PayloadType.lookup(128).should be_nil
      end
    end

    describe ".audio?" do
      it "returns true for PCMU (0)" do
        RSIP::RTP::PayloadType.audio?(0).should be true
      end

      it "returns true for GSM (3)" do
        RSIP::RTP::PayloadType.audio?(3).should be true
      end

      it "returns false for JPEG (26)" do
        RSIP::RTP::PayloadType.audio?(26).should be false
      end

      it "returns false for dynamic (96)" do
        RSIP::RTP::PayloadType.audio?(96).should be false
      end
    end

    describe ".video?" do
      it "returns true for JPEG (26)" do
        RSIP::RTP::PayloadType.video?(26).should be true
      end

      it "returns true for H263 (34)" do
        RSIP::RTP::PayloadType.video?(34).should be true
      end

      it "returns false for PCMU (0)" do
        RSIP::RTP::PayloadType.video?(0).should be false
      end

      it "returns false for dynamic (100)" do
        RSIP::RTP::PayloadType.video?(100).should be false
      end
    end
  end

  describe RSIP::RTP::RTCP do
    describe ".parse" do
      it "parses a sender report (SR, PT=200)" do
        # V=2, P=0, RC=0, PT=200, length=6 (7 32-bit words - 1)
        # SSRC=0x11111111
        # NTP ts MSW=0, LSW=0, RTP ts=0, packet count=100, octet count=2000
        data = [0x80, 0xc8, 0x00, 0x06,
                0x11, 0x11, 0x11, 0x11,
                0x00, 0x00, 0x00, 0x00,
                0x00, 0x00, 0x00, 0x00,
                0x00, 0x00, 0x00, 0x00,
                0x00, 0x00, 0x00, 0x64,
                0x00, 0x00, 0x07, 0xd0].pack("C*")

        packets = RSIP::RTP::RTCP.parse(data)
        packets.size.should == 1
        sr = packets.first
        sr.version.should == 2
        sr.padding.should == 0
        sr.count.should == 0
        sr.packet_type.should == 200
        sr.length.should == 6
        sr.ssrc.should == 0x11111111

        sr.ntp_timestamp.should == [0, 0]
        sr.rtp_timestamp.should == 0
        sr.sender_packet_count.should == 100
        sr.sender_octet_count.should == 2000
      end

      it "parses a receiver report (RR, PT=201) with report blocks" do
        # V=2, P=0, RC=1 (one report block), PT=201, length
        # 1 header + 1 SSRC + 1 report block (6 words) = 8 words, length = 7
        data = [0x81, 0xc9, 0x00, 0x07,
                0x22, 0x22, 0x22, 0x22,
                0x33, 0x33, 0x33, 0x33, # SSRC of source
                0x05, # fraction lost
                0x00, 0x00, 0x0a,        # cumulative lost = 10 (3 bytes)
                0x00, 0x01, 0x23, 0x45,  # extended highest seq
                0x00, 0x00, 0x00, 0x0f,  # jitter
                0x00, 0x00, 0x00, 0x64,  # LSR
                0x00, 0x00, 0x00, 0x05].pack("C*") # DLSR

        packets = RSIP::RTP::RTCP.parse(data)
        packets.size.should == 1
        rr = packets.first
        rr.version.should == 2
        rr.packet_type.should == 201
        rr.count.should == 1
        rr.ssrc.should == 0x22222222

        rr.reports.size.should == 1
        report = rr.reports.first
        report[:ssrc].should == 0x33333333
        report[:fraction_lost].should == 5
        report[:cumulative_lost].should == 10
        report[:highest_seq].should == 0x12345
        report[:jitter].should == 15
        report[:lsr].should == 100
        report[:dlsr].should == 5
      end

      it "parses an SDES packet (PT=202)" do
        # V=2, P=0, RC=1, PT=202, length
        # 1 header + 1 SSRC = 2 words, plus CNAME item
        # CNAME type=1, length=5, "abcde"
        # followed by null octet + padding to 32-bit boundary
        # SSRC word: 4 bytes, CNAME: 2 (type+len) + 5 (value) = 7 bytes
        # Total after SSRC: 7 bytes, pad to 12 (4+4+4 boundaries): need 3+? no...
        # Actually: SSRC (4) + type(1) + len(1) + value(5) = 11 bytes
        # + null terminator (1) = 12 bytes = 3 words (12 bytes)
        # Total words = 1 (header) + 1 (SSRC) + 3 (SDES items) = 5 words, length = 4

        # Actually, let me re-think SDES padding.
        # SDES chunk per SSRC: SSRC (4 bytes) + items... terminated by null + padding to 32-bit boundary
        # CNAME item: type=1 (1 byte), length=5 (1 byte), value "abcde" (5 bytes) = 7 bytes
        # Then end marker (0): 1 byte. Total in chunk: 4 + 7 + 1 = 12 bytes = 3 words.
        # Packet: header(1 word) + chunk(3 words) = 4 words, length = 3

        data = [0x81, 0xca, 0x00, 0x03,
                0x44, 0x44, 0x44, 0x44,
                0x01,           # CNAME type
                0x05,           # length = 5
                0x61, 0x62, 0x63, 0x64, 0x65, # "abcde"
                0x00, 0x00, 0x00].pack("C*") # null terminator + padding

        packets = RSIP::RTP::RTCP.parse(data)
        packets.size.should == 1
        sdes = packets.first
        sdes.version.should == 2
        sdes.packet_type.should == 202
        sdes.ssrc.should == 0x44444444

        sdes.items.should be_an_instance_of(Array)
        cname = sdes.items.find { |i| i[:type] == 1 }
        cname.should_not be_nil
        cname[:value].should == "abcde"
      end

      it "parses a BYE packet (PT=203)" do
        # V=2, P=0, RC=1, PT=203, length
        # 1 SSRC (4 bytes) = 1 word. Header + 1 = 2 words, length = 1
        data = [0x81, 0xcb, 0x00, 0x01,
                0x55, 0x55, 0x55, 0x55].pack("C*")

        packets = RSIP::RTP::RTCP.parse(data)
        packets.size.should == 1
        bye = packets.first
        bye.version.should == 2
        bye.packet_type.should == 203
        bye.count.should == 1
        bye.ssrcs.should == [0x55555555]
      end

      it "parses a BYE packet with reason" do
        # SSRC=0x66666666, reason length=3, "bye"
        # Header(4) + SSRC(4) + reason_len(1) + "bye"(3) = 12 bytes = 3 words, length=2
        data = [0x81, 0xcb, 0x00, 0x02,
                0x66, 0x66, 0x66, 0x66,
                0x03, # 1-octet reason length (RFC 3550 s.6.6)
                0x62, 0x79, 0x65].pack("C*") # "bye"

        packets = RSIP::RTP::RTCP.parse(data)
        packets.size.should == 1
        bye = packets.first
        bye.ssrcs.should == [0x66666666]
        bye.reason.should == "bye"
      end

      it "parses an APP packet (PT=204)" do
        data = [0x80, 0xcc, 0x00, 0x02,
                0x77, 0x77, 0x77, 0x77,
                0x41, 0x42, 0x43, 0x44].pack("C*") # name = "ABCD"

        packets = RSIP::RTP::RTCP.parse(data)
        packets.size.should == 1
        app = packets.first
        app.version.should == 2
        app.packet_type.should == 204
        app.ssrc.should == 0x77777777
      end

      it "parses an unknown packet type with just the header" do
        data = [0x80, 0x7f, 0x00, 0x01,
                0x88, 0x88, 0x88, 0x88].pack("C*")

        packets = RSIP::RTP::RTCP.parse(data)
        packets.size.should == 1
        pk = packets.first
        pk.version.should == 2
        pk.packet_type.should == 127
        pk.ssrc.should == 0x88888888
      end

      it "parses multiple RTCP packets in a compound" do
        # SR + BYE in one buffer
        sr = [0x80, 0xc8, 0x00, 0x06,
              0x11, 0x11, 0x11, 0x11,
              0x00, 0x00, 0x00, 0x00,
              0x00, 0x00, 0x00, 0x00,
              0x00, 0x00, 0x00, 0x00,
              0x00, 0x00, 0x00, 0x64,
              0x00, 0x00, 0x07, 0xd0].pack("C*")
        bye = [0x80, 0xcb, 0x00, 0x01,
               0x55, 0x55, 0x55, 0x55].pack("C*")

        packets = RSIP::RTP::RTCP.parse(sr + bye)
        packets.size.should == 2
        packets[0].packet_type.should == 200
        packets[1].packet_type.should == 203
      end

      it "raises ArgumentError for data shorter than 4 bytes" do
        -> { RSIP::RTP::RTCP.parse("\x80") }
          .should raise_error(ArgumentError, /at least 4 bytes/)
      end
    end
  end
end
