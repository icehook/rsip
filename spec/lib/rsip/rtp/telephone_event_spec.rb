require "spec_helper"

describe RSIP::RTP::TelephoneEvent do
  # RFC 4733 Section 2.3: payload format for named events.
  #   0                   1                   2                   3
  #   0 1 2 3 4 5 6 7 8 9 0 1 2 3 4 5 6 7 8 9 0 1 2 3 4 5 6 7 8 9 0 1
  #  +-+-+-+-+-+-+-+-+-+-+-+-+-+-+-+-+-+-+-+-+-+-+-+-+-+-+-+-+-+-+-+-+
  #  |     event     |E|R| volume    |          duration             |
  #  +-+-+-+-+-+-+-+-+-+-+-+-+-+-+-+-+-+-+-+-+-+-+-+-+-+-+-+-+-+-+-+-+
  describe ".parse" do
    it "decodes the four payload fields" do
      event = described_class.parse([0x05, 0x0A, 0x00, 0xA0].pack("C4"))

      expect(event.event).to eq(5)
      expect(event.end_bit).to eq(false)
      expect(event.volume).to eq(10)
      expect(event.duration).to eq(160)
    end

    # RFC 4733 Section 2.3.3: the sender MUST set the R bit to zero and the
    # receiver MUST ignore it.
    it "ignores the reserved bit when decoding" do
      event = described_class.parse([0x01, 0x4A, 0x00, 0x50].pack("C4"))

      expect(event.volume).to eq(10)
      expect(event.duration).to eq(80)
    end
  end

  describe "#serialize" do
    it "writes the fields in network byte order with the end bit" do
      event = described_class.new(event: 5, duration: 160, volume: 10, end_bit: true)

      expect(event.serialize.bytes).to eq([0x05, 0x8A, 0x00, 0xA0])
    end
  end

  describe "field assignment" do
    # The wire fields keep their ranges when a caller assigns them directly, so
    # an out-of-range value can never be packed into another field's bits.
    it "rejects out-of-range values assigned after construction" do
      event = described_class.new(event: 5, duration: 160, volume: 10)

      expect { event.event = 256 }.to raise_error(ArgumentError)
      expect { event.volume = 64 }.to raise_error(ArgumentError)
      expect { event.duration = 0x10000 }.to raise_error(ArgumentError)
    end

    it "serializes an in-range assignment" do
      event = described_class.new(event: 5, duration: 160, volume: 10)
      event.volume = 63
      event.end_bit = true

      expect(event.serialize.bytes).to eq([0x05, 0xBF, 0x00, 0xA0])
    end
  end

  describe "field ranges" do
    # RFC 4733 Section 2.3.1: the event field is 0 to 255. Section 2.3.4: volume
    # ranges from 0 to 63. Section 2.3.5: a sender MUST NOT transmit a zero
    # duration for events that are not states, and this library models no states.
    it "rejects values outside the payload field ranges" do
      expect { described_class.new(event: 256, duration: 1) }.to raise_error(ArgumentError)
      expect { described_class.new(event: 1, duration: 1, volume: 64) }.to raise_error(ArgumentError)
      expect { described_class.new(event: 1, duration: 0) }.to raise_error(ArgumentError)
    end
  end
end
