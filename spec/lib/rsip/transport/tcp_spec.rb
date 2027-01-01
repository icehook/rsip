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

  # RFC 3261 Section 7.4.2: a message that repeats Content-Length with two different
  # values has no knowable body boundary. The framer must refuse it rather than split
  # the stream at a length the message parser would reject.
  it "refuses a frame whose Content-Length spellings disagree" do
    message = "SIP/2.0 200 OK\r\nContent-Length: 9\r\nl: 3\r\n\r\nabc"

    fake_socket = Class.new do
      def initialize(chunks)
        @chunks = chunks
      end

      def readpartial(_size)
        raise EOFError if @chunks.empty?

        @chunks.shift
      end
    end.new([message])

    transport = RSIP::Transport::TCP.new

    expect { transport.receive_message(fake_socket) }
      .to raise_error(RSIP::SIPError, /Conflicting Content-Length/)
  end

  it "frames a compact length header with multibyte headers and body before the next message" do
    body = "\u00E9"
    message = "SIP/2.0 200 OK\r\nSubject: caf\u00E9\r\nL : #{body.bytesize}\r\n\r\n#{body}"
    following = "SIP/2.0 204 No Content\r\nContent-Length: 0\r\n\r\n"
    chunks = [message[0...-1], body + following]
    socket = double
    socket.stub(:readpartial) { chunks.empty? ? raise(EOFError) : chunks.shift }

    transport = described_class.new

    parsed = transport.receive_message(socket)
    parsed.bytesize.should == message.bytesize
    parsed.b.should == message.b
    transport.receive_message(socket).should == following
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
  it "raises a framing error when the buffer exceeds the cap without a complete frame" do
    # Stream that never terminates headers: no "\r\n\r\n" ever arrives.
    fake_socket = Class.new do
      def initialize(chunks)
        @chunks = chunks
      end

      def readpartial(_size)
        raise EOFError if @chunks.empty?

        @chunks.shift
      end
    end.new(["x" * 4096] * 300)

    transport = RSIP::Transport::TCP.new

    -> { transport.receive_message(fake_socket) }.should raise_error(RSIP::SIPError, /framing exceeded/)
  end

  it "frames pipelined messages whose aggregate exceeds the cap one at a time" do
    # Two complete frames arriving in one read; each body alone exceeds
    # MAX_BUFFER_SIZE, so the aggregate stream is well past the cap -- but
    # each message frames individually and must not be discarded.
    body = "a" * (RSIP::Transport::TCP::MAX_BUFFER_SIZE + 1024)
    msg1 = "MESSAGE sip:a@example.com SIP/2.0\r\nContent-Length: #{body.bytesize}\r\n\r\n#{body}"
    msg2 = "MESSAGE sip:b@example.com SIP/2.0\r\nContent-Length: #{body.bytesize}\r\n\r\n#{body}"

    # The advisory precondition: the batch really does exceed the cap.
    (msg1 + msg2).bytesize.should > RSIP::Transport::TCP::MAX_BUFFER_SIZE

    fake_socket = Class.new do
      def initialize(chunks)
        @chunks = chunks
      end

      def readpartial(_size)
        raise EOFError if @chunks.empty?

        @chunks.shift
      end
    end.new([msg1 + msg2])

    transport = RSIP::Transport::TCP.new
    first = transport.receive_message(fake_socket)
    first.bytesize.should == msg1.bytesize

    second = transport.receive_message(fake_socket)
    second.bytesize.should == msg2.bytesize
  end

end
