require "spec_helper"
require "socket"
require "timeout"
require "rsip/transport"
require "rsip/transport/sctp"

describe RSIP::Transport::SCTP do
  it "reuses a pooled connection for the same host and port" do
    fake_socket = Object.new
    calls = 0
    connector = lambda do |_host, _port|
      calls += 1
      fake_socket
    end

    transport = RSIP::Transport::SCTP.new(:connector => connector)

    a = transport.connect("127.0.0.1", 5060)
    b = transport.connect("127.0.0.1", 5060)

    a.should equal(b)
    calls.should == 1
  end

  it "creates a new connection to a different host or port" do
    fake_socket1 = Object.new
    fake_socket2 = Object.new
    fake_socket3 = Object.new
    call_count = 0
    connector = lambda do |_host, _port|
      call_count += 1
      case call_count
      when 1 then fake_socket1
      when 2 then fake_socket2
      when 3 then fake_socket3
      end
    end

    transport = RSIP::Transport::SCTP.new(:connector => connector)

    a = transport.connect("127.0.0.1", 5060)
    b = transport.connect("127.0.0.2", 5060)
    c = transport.connect("127.0.0.1", 5061)

    a.should equal(fake_socket1)
    b.should equal(fake_socket2)
    c.should equal(fake_socket3)
    call_count.should == 3
  end

  it "sends bytes via send_message to a stubbed socket" do
    written = nil
    fake_socket = Class.new do
      define_method(:write) do |data|
        written = data
      end

      define_method(:closed?) do
        false
      end
    end.new

    transport = RSIP::Transport::SCTP.new(:connector => ->(_h, _p) { fake_socket })
    payload = "INVITE sip:bob@example.com SIP/2.0\r\nContent-Length: 0\r\n\r\n"
    transport.send_message(payload, "127.0.0.1", 5060)
    written.should == payload
  end

  it "returns nil from receive_message on EOF" do
    fake_socket = Class.new do
      def readpartial(_size)
        raise EOFError
      end
    end.new

    transport = RSIP::Transport::SCTP.new
    transport.receive_message(fake_socket).should.nil?
  end

  it "returns data from receive_message" do
    fake_socket = Class.new do
      def readpartial(_size)
        "SIP/2.0 200 OK\r\nContent-Length: 5\r\n\r\nhello"
      end
    end.new

    transport = RSIP::Transport::SCTP.new
    parsed = transport.receive_message(fake_socket)
    parsed.should == "SIP/2.0 200 OK\r\nContent-Length: 5\r\n\r\nhello"
  end

  it "closes a specific connection" do
    closed = false
    fake_socket = Class.new do
      define_method(:close) do
        closed = true
      end

      define_method(:closed?) do
        false
      end
    end.new

    transport = RSIP::Transport::SCTP.new(:connector => ->(_h, _p) { fake_socket })
    transport.connect("127.0.0.1", 5060)
    transport.close_connection("127.0.0.1", 5060)
    closed.should == true
  end

  it "closes all connections" do
    close_count = 0
    fake_socket1 = Class.new do
      define_method(:close) do
        close_count += 1
      end

      define_method(:closed?) do
        false
      end
    end.new

    fake_socket2 = Class.new do
      define_method(:close) do
        close_count += 1
      end

      define_method(:closed?) do
        false
      end
    end.new

    call_count = 0
    connector = lambda do |_h, _p|
      call_count += 1
      call_count == 1 ? fake_socket1 : fake_socket2
    end

    transport = RSIP::Transport::SCTP.new(:connector => connector)
    transport.connect("127.0.0.1", 5060)
    transport.connect("127.0.0.2", 5060)
    transport.close_all
    close_count.should == 2
  end

  describe "SCTP availability" do
    it "raises SocketError with descriptive message when SCTP is unavailable" do
      transport = RSIP::Transport::SCTP.new
      original_new = Socket.method(:new)
      # Deterministic: force Socket.new to fail regardless of kernel SCTP support.
      Socket.define_singleton_method(:new) do |*_args|
        raise SocketError, "SCTP not supported on this system"
      end
      begin
        transport.connect("127.0.0.1", 5060)
        flunk("expected SocketError")
      rescue SocketError => e
        e.message.should match(/SCTP/)
      ensure
        Socket.define_singleton_method(:new, original_new)
      end
    end

    it "allows custom connector to handle SCTP unavailability gracefully" do
      handled = false
      connector = lambda do |_host, _port|
        raise SocketError, "SCTP not available"
      end

      transport = RSIP::Transport::SCTP.new(:connector => connector)
      begin
        transport.connect("127.0.0.1", 5060)
      rescue SocketError => e
        handled = true
        e.message.should == "SCTP not available"
      end
      handled.should == true
    end
  end
end
