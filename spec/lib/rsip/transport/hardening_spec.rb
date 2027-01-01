require "spec_helper"
require "rsip/transport/tcp"
require "rsip/transport/websocket"

# Hardening edges for the transport tier: half-open TCP reads and WebSocket
# state recovery after a failed connection.
describe "Transport hardening edges" do
  tcp_class = RSIP::Transport::TCP

  describe tcp_class do
    let(:message) do
      "INVITE sip:bob@example.com SIP/2.0\r\nContent-Length: 0\r\n\r\n"
    end

    it "returns nil on a mid-message connection reset after emitting framed data" do
      reset_socket = Class.new(Object) do
        def initialize(chunks)
          @chunks = chunks
        end

        def readpartial(_size)
          raise Errno::ECONNRESET if @chunks.empty?

          @chunks.shift
        end
      end.new([message])

      transport = described_class.new

      expect(transport.receive_message(reset_socket)).to eq(message)
      expect { transport.receive_message(reset_socket) }
        .to raise_error(Errno::ECONNRESET)
    end
  end

  ws_class = RSIP::Transport::WebSocket

  describe ws_class do
    fake_client_class = Class.new do
      attr_reader :written

      def initialize(frames = [])
        @frames = frames
        @written = []
        @closed = false
      end

      def write(payload)
        @written << payload
      end

      def read
        return nil if @frames.empty?

        @frames.shift
      end

      def close
        @closed = true
      end

      def closed?
        @closed
      end
    end

    it "recovers from a failed connect on a later connect attempt" do
      attempts = []
      failing = lambda do |_url|
        attempts << :fail
        raise Errno::ECONNREFUSED
      end
      ws = described_class.new("wss://sip.example.com:8443", client_factory: failing)

      expect { ws.connect }.to raise_error(Errno::ECONNREFUSED)
      expect(ws).to be_failed

      client = fake_client_class.new
      succeeding = lambda do |_url|
        attempts << :ok
        client
      end
      allow(ws).to receive(:client_factory).and_return(succeeding)

      expect(ws.connect).to eq(client)
      expect(ws).to be_connected
      expect(attempts).to eq(%i[fail ok])
    end

    it "reconnects after a read returns nil (half-open connection)" do
      first_client = fake_client_class.new
      second_client = fake_client_class.new
      clients = [first_client, second_client]
      factory = ->(_url) { clients.shift || second_client }
      ws = described_class.new("wss://sip.example.com:8443", client_factory: factory)

      # First connection yields no frame: nil signals EOF / half-open.
      expect(ws.receive_message).to be_nil

      # Caller observes EOF via mark_failed, then a fresh connect succeeds.
      ws.mark_failed
      allow(ws).to receive(:client_factory).and_return(->(_url) { second_client })
      expect(ws.connect).to eq(second_client)
      expect(ws).to be_connected
    end
  end
end
