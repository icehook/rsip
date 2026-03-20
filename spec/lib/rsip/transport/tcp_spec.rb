require "spec_helper"
require "socket"
require "timeout"
require "rsip/transport"
require "rsip/transport/tcp"

describe RSIP::Transport::TCP do
  it "reuses a pooled connection for the same host and port" do
    fake_socket = Object.new
    calls = 0
    connector = lambda do |_host, _port|
      calls += 1
      fake_socket
    end

    transport = RSIP::Transport::TCP.new(:connector => connector)

    a = transport.connect("127.0.0.1", 5060)
    b = transport.connect("127.0.0.1", 5060)

    a.should equal(b)
    calls.should == 1
  end

  it "extracts one framed SIP message from partial reads" do
    message = "SIP/2.0 200 OK\r\nContent-Length: 5\r\n\r\nhello"

    fake_socket = Class.new do
      def initialize(chunks)
        @chunks = chunks
      end

      def readpartial(_size)
        raise EOFError if @chunks.empty?

        @chunks.shift
      end
    end.new([message[0, 10], message[10, 12], message[22..-1]])

    transport = RSIP::Transport::TCP.new
    parsed = transport.receive_message(fake_socket)

    parsed.should == message
  end

  it "returns nil when EOF happens with no buffered data" do
    fake_socket = Class.new do
      def readpartial(_size)
        raise EOFError
      end
    end.new

    transport = RSIP::Transport::TCP.new
    transport.receive_message(fake_socket).should == nil
  end

  it "sends bytes to a live TCP server" do
    server = TCPServer.new("127.0.0.1", 0)
    port = server.addr[1]
    received = nil

    server_thread = Thread.new do
      client = server.accept
      received = client.readpartial(4096)
      client.close
      server.close
    end

    begin
      transport = RSIP::Transport::TCP.new
      payload = "INVITE sip:bob@example.com SIP/2.0\r\nContent-Length: 0\r\n\r\n"
      transport.send_message(payload, "127.0.0.1", port)
      transport.close_all

      Timeout.timeout(2) { server_thread.join }
      received.should == payload
    ensure
      server.close rescue nil
      server_thread.kill if server_thread.alive?
    end
  end
end
