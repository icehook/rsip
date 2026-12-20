module RSIP
  module RTP
    # RFC 4733 named telephone events: DTMF digits and other tones.
    #
    # The payload is four bytes (Section 2.3):
    #
    #   0                   1                   2                   3
    #   0 1 2 3 4 5 6 7 8 9 0 1 2 3 4 5 6 7 8 9 0 1 2 3 4 5 6 7 8 9 0 1
    #  +-+-+-+-+-+-+-+-+-+-+-+-+-+-+-+-+-+-+-+-+-+-+-+-+-+-+-+-+-+-+-+-+
    #  |     event     |E|R| volume    |          duration             |
    #  +-+-+-+-+-+-+-+-+-+-+-+-+-+-+-+-+-+-+-+-+-+-+-+-+-+-+-+-+-+-+-+-+
    #
    # * event is 0 to 255 (Section 2.3.1)
    # * the E bit marks the packet that carries the end of the event (2.3.2)
    # * the R bit is reserved: senders set it to zero, receivers ignore it (2.3.3)
    # * volume is 0 to 63 dBm0, larger values meaning lower volume (2.3.4)
    # * duration counts timestamp units (2.3.5)
    #
    # No state events are modeled, so encoding rejects a zero duration, which
    # Section 2.3.5 reserves for states. Decoding still accepts it, because a
    # receiver meets such reports on the wire.
    class TelephoneEvent
      MAX_EVENT = 255
      MAX_VOLUME = 63
      MAX_DURATION = 0xFFFF
      END_BIT = 0x80
      VOLUME_MASK = 0x3F

      # @return [Integer] event code, 0 to 255
      # @return [Integer] volume in dBm0, 0 to 63
      # @return [Integer] duration in timestamp units
      # @return [Boolean] true when this payload carries the end of the event
      attr_reader :event, :volume, :duration, :end_bit

      # @param event [Integer] event code, 0 to 255
      # @param duration [Integer] duration in timestamp units, 1 to 65535
      # @param volume [Integer] volume in dBm0, 0 to 63
      # @param end_bit [Boolean] set the E bit
      # @raise [ArgumentError] when a field is outside its range
      def initialize(event:, duration:, volume: 0, end_bit: false)
        self.event = event
        self.volume = volume
        self.duration = duration
        if @duration < 1
          raise ArgumentError, "duration must be an integer from 1 to #{MAX_DURATION}"
        end

        self.end_bit = end_bit
      end

      # The writers enforce the field ranges, because the packed layout gives the
      # event field one byte and shares the second byte between the E bit and the
      # volume. A value outside its field would spill into its neighbour.
      #
      # @param value [Integer] event code, 0 to 255
      # @return [Integer]
      # @raise [ArgumentError] when the value is outside the field
      def event=(value)
        @event = check_range(value, 0, MAX_EVENT, "event")
      end

      # @param value [Integer] volume in dBm0, 0 to 63
      # @return [Integer]
      # @raise [ArgumentError] when the value is outside the field
      def volume=(value)
        @volume = check_range(value, 0, MAX_VOLUME, "volume")
      end

      # Accepts zero because RFC 4733 Section 2.3.5 reserves it for state events,
      # which a receiver meets on the wire. The constructor rejects it for the
      # events this library sends.
      #
      # @param value [Integer] duration in timestamp units, 0 to 65535
      # @return [Integer]
      # @raise [ArgumentError] when the value is outside the field
      def duration=(value)
        @duration = check_range(value, 0, MAX_DURATION, "duration")
      end

      # @param value [Boolean] set the E bit
      # @return [Boolean]
      def end_bit=(value)
        @end_bit = value ? true : false
      end

      # Parses the four-byte payload of a telephone-event packet.
      #
      # RFC 4733 Section 2.3.3: the reserved bit is ignored on receipt, so only
      # its position matters here.
      #
      # @param data [String] binary payload, at least 4 bytes
      # @return [TelephoneEvent]
      # @raise [ArgumentError] when the payload is shorter than 4 bytes
      def self.parse(data)
        raise ArgumentError, "telephone-event payload requires 4 bytes" if data.to_s.bytesize < 4

        bytes = data.bytes
        event = allocate
        event.event = bytes[0]
        event.duration = (bytes[2] << 8) | bytes[3]
        event.volume = bytes[1] & VOLUME_MASK
        event.end_bit = (bytes[1] & END_BIT) != 0
        event
      end

      # @return [Boolean] true when this payload carries the end of the event
      def end?
        @end_bit
      end

      # @return [String] the four-byte payload
      def serialize
        [@event, (@end_bit ? END_BIT : 0) | @volume, @duration >> 8, @duration & 0xFF].pack("C4")
      end

      private

      # @param value [Object] candidate field value
      # @param min [Integer] smallest allowed value
      # @param max [Integer] largest allowed value
      # @param name [String] field name for the error message
      # @return [Integer] the validated value
      # @raise [ArgumentError] when the value is not an integer in range
      def check_range(value, min, max, name)
        unless value.is_a?(Integer) && value.between?(min, max)
          raise ArgumentError, "#{name} must be an integer from #{min} to #{max}"
        end

        value
      end
    end
  end
end
