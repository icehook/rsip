require "spec_helper"
require "timeout"
require "rsip/transport"
require "rsip/transport/manager"
require "rsip/transport/udp"
require "rsip/transport/tcp"

describe "Transport integration" do
  class IntegrationTransactionLayer
    attr_reader :matched_client

    def match_client(response)
      @matched_client = response
      :client_txn
    end

    def match_server(_request)
      :server_txn
    end
  end

  let(:server) { SpecSupport::MockSIPServer.new.start }
  let(:udp) { RSIP::Transport::UDP.new("127.0.0.1", 0) }
  let(:tcp) { RSIP::Transport::TCP.new }
  let(:txn) { IntegrationTransactionLayer.new }
  let(:manager) do
    RSIP::Transport::Manager.new(
      { :udp => udp, :tcp => tcp },
      :transaction_layer => txn,
      :max_udp_bytes => 512,
      :sent_by => "proxy.example.com:5060"
    )
  end

  after do
    udp.close
    tcp.close_all
    server.stop
  end

  it "sends via UDP and dispatches inbound response" do
    request = RSIP::Message.parse("OPTIONS sip:bob@example.com SIP/2.0\r\nVia: SIP/2.0/UDP ua.example.com:5060;branch=z9hG4bKrequ1\r\nFrom: <sip:alice@example.com>;tag=1\r\nTo: <sip:bob@example.com>\r\nCall-ID: integ-1@example.com\r\nCSeq: 1 OPTIONS\r\nContent-Length: 0\r\n\r\n")

    manager.send_request(request, :transport => :udp, :host => "127.0.0.1", :port => server.udp_port)

    packet = nil
    Timeout.timeout(2) do
      packet = udp.receive_datagram
    end

    result = manager.receive_inbound(packet[:data], :source_host => packet[:host], :source_port => packet[:port])

    result[:transaction].should == :client_txn
    txn.matched_client.should be_an_instance_of(RSIP::Message::SIPResponse)
    server.received_udp.first.should include("Via: SIP/2.0/UDP proxy.example.com:5060;branch=z9hG4bK")
  end

  it "sends via TCP and dispatches inbound framed response" do
    request = RSIP::Message::MessageHelper.build_message(
      "sip:bob@example.com",
      :body => "x" * 700,
      :from => "<sip:alice@example.com>;tag=1",
      :to => "<sip:bob@example.com>",
      :call_id => "integ-tcp@example.com",
      :cseq => 1
    )

    manager.send_request(request, :transport => :tcp, :host => "127.0.0.1", :port => server.tcp_port)

    socket = tcp.connect("127.0.0.1", server.tcp_port)
    payload = nil
    Timeout.timeout(2) do
      payload = tcp.receive_message(socket)
    end

    result = manager.receive_inbound(payload)

    result[:transaction].should == :client_txn
    txn.matched_client.should be_an_instance_of(RSIP::Message::SIPResponse)
    server.received_tcp.first.should include("MESSAGE sip:bob@example.com SIP/2.0")
  end
end
