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
end
