require "spec_helper"
require "socket"
require "timeout"
require "rsip/transport"
require "rsip/transport/udp"

describe RSIP::Transport::UDP do
  let(:receiver) { RSIP::Transport::UDP.new("127.0.0.1", 0) }
  let(:sender) { RSIP::Transport::UDP.new("127.0.0.1", 0) }

  after do
    receiver.close
    sender.close
  end

  it "sends and receives one datagram" do
    local = receiver.local_address
    payload = "MESSAGE sip:bob@example.com SIP/2.0\r\nContent-Length: 0\r\n\r\n"

    sender.send_datagram(payload, local[:host], local[:port])

    message = nil
    Timeout.timeout(1) do
      message = receiver.receive_datagram
    end

    message[:data].should == payload
    message[:host].should == "127.0.0.1"
  end

  it "raises when payload exceeds mtu" do
    udp = RSIP::Transport::UDP.new("127.0.0.1", 0, :mtu => 10)

    begin
      lambda {
        udp.send_datagram("x" * 11, "127.0.0.1", 5060)
      }.should raise_error(RSIP::Transport::UDP::MessageTooLargeError)
    ensure
      udp.close
    end
  end

  it "opens a fresh socket on first use after close" do
    first = double(:addr => ["AF_INET", 5001, "localhost", "127.0.0.1"], :closed? => false)
    first.stub(:bind)
    first.should_receive(:close).once
    second = double(:addr => ["AF_INET", 5002, "localhost", "127.0.0.1"], :closed? => false)
    second.stub(:bind)
    second.stub(:close)
    UDPSocket.stub(:new).and_return(first, second)

    receiver.local_address[:port].should == 5001
    receiver.close
    receiver.close
    receiver.local_address[:port].should == 5002
  end

  it "exposes local bind host and port" do
    local = receiver.local_address
    local[:host].should == "127.0.0.1"
    local[:port].should be > 0
  end
end
