require "spec_helper"
require "rsip/transport"
require "rsip/transport/websocket"

describe RSIP::Transport::WebSocket do
  class FakeWebSocketClient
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

  it "uses one frame per outbound SIP message" do
    client = FakeWebSocketClient.new
    factory = lambda { |_url| client }
    transport = RSIP::Transport::WebSocket.new("wss://example.com/ws", :client_factory => factory)

    transport.send_message("MESSAGE sip:bob@example.com SIP/2.0\r\nContent-Length: 0\r\n\r\n")

    client.written.length.should == 1
    client.written.first.should include("MESSAGE sip:bob@example.com SIP/2.0")
  end

  it "returns one inbound frame as one SIP message" do
    frame = "SIP/2.0 200 OK\r\nContent-Length: 0\r\n\r\n"
    client = FakeWebSocketClient.new([frame])
    factory = lambda { |_url| client }
    transport = RSIP::Transport::WebSocket.new("wss://example.com/ws", :client_factory => factory)

    transport.receive_message.should == frame
  end

  it "returns nil when websocket yields no frame" do
    client = FakeWebSocketClient.new([])
    factory = lambda { |_url| client }
    transport = RSIP::Transport::WebSocket.new("wss://example.com/ws", :client_factory => factory)

    transport.receive_message.should == nil
  end

  it "supports reconnect after close" do
    first = FakeWebSocketClient.new
    second = FakeWebSocketClient.new
    calls = 0
    factory = lambda do |_url|
      calls += 1
      calls == 1 ? first : second
    end
    transport = RSIP::Transport::WebSocket.new("wss://example.com/ws", :client_factory => factory)

    transport.send_message("ping")
    transport.close
    transport.send_message("pong")

    first.written.should == ["ping"]
    second.written.should == ["pong"]
  end

  # ---------------------------------------------------------------------------
  # Connection state machine (RFC 7118)
  # ---------------------------------------------------------------------------

  describe "connection state lifecycle" do
    let(:fake_client_class) do
      Class.new do
        attr_reader :written, :closed_called

        def initialize
          @written = []
          @closed_called = false
        end

        def write(payload)
          @written << payload
        end

        def read
          "MESSAGE sip:alice@example.com SIP/2.0"
        end

        def close
          @closed_called = true
        end

        def closed?
          false
        end
      end
    end

    let(:factory) { ->(_url) { fake_client_class.new } }

    it "starts in :disconnected state" do
      ws = described_class.new("wss://sip.example.com:8443", client_factory: factory)
      expect(ws.connection_state).to eq(:disconnected)
      expect(ws).to be_disconnected
      expect(ws).not_to be_connected
    end

    it "transitions to :connecting then :open on connect" do
      ws = described_class.new("wss://sip.example.com:8443", client_factory: factory)
      ws.connect
      expect(ws.connection_state).to eq(:open)
      expect(ws).to be_connected
    end

    it "transitions to :closed on close" do
      ws = described_class.new("wss://sip.example.com:8443", client_factory: factory)
      ws.connect
      ws.close
      expect(ws.connection_state).to eq(:closed)
      expect(ws).not_to be_connected
    end

    it "transitions to :failed on connect error" do
      failing_factory = ->(_url) { raise Errno::ECONNREFUSED, "Connection refused" }
      ws = described_class.new("wss://sip.example.com:8443", client_factory: failing_factory)

      expect { ws.connect }.to raise_error(Errno::ECONNREFUSED)
      expect(ws.connection_state).to eq(:failed)
      expect(ws).to be_failed
    end

    it "mark_failed transitions to :failed state" do
      ws = described_class.new("wss://sip.example.com:8443", client_factory: factory)
      ws.connect
      ws.mark_failed
      expect(ws.connection_state).to eq(:failed)
      expect(ws).to be_failed
    end

    it "reconnects from :closed state" do
      ws = described_class.new("wss://sip.example.com:8443", client_factory: factory)
      ws.connect
      ws.close
      expect(ws.connection_state).to eq(:closed)

      ws.connect
      expect(ws.connection_state).to eq(:open)
    end

    it "STATES lists all valid states" do
      expect(described_class::STATES).to match_array(%i[disconnected connecting open closed failed])
    end
  end
end
