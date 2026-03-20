require "spec_helper"
require "rsip/transport"
require "rsip/transport/manager"

describe RSIP::Transport::Manager do
  class FakeUDPTransport
    attr_reader :calls

    def initialize
      @calls = []
    end

    def send_datagram(payload, host, port)
      @calls << { :payload => payload, :host => host, :port => port }
    end
  end

  class FakeTCPTransport
    attr_reader :calls

    def initialize
      @calls = []
    end

    def send_message(payload, host, port)
      @calls << { :payload => payload, :host => host, :port => port }
    end
  end

  class FakeTransactionLayer
    attr_reader :matched_client, :matched_server

    def match_client(response)
      @matched_client = response
      :client_txn
    end

    def match_server(request)
      @matched_server = request
      :server_txn
    end
  end

  let(:udp) { FakeUDPTransport.new }
  let(:tcp) { FakeTCPTransport.new }
  let(:txn) { FakeTransactionLayer.new }
  let(:manager) do
    described_class.new(
      { :udp => udp, :tcp => tcp },
      :transaction_layer => txn,
      :max_udp_bytes => 500,
      :sent_by => "proxy.example.com:5060"
    )
  end

  it "selects UDP for small request payloads" do
    request = RSIP::Message.parse("OPTIONS sip:bob@example.com SIP/2.0\r\nVia: SIP/2.0/UDP ua.example.com:5060;branch=z9hG4bK1\r\nFrom: <sip:alice@example.com>;tag=1\r\nTo: <sip:bob@example.com>\r\nCall-ID: opt-1@example.com\r\nCSeq: 1 OPTIONS\r\nContent-Length: 0\r\n\r\n")
    manager.select_transport(request).should == :udp
  end

  it "selects TCP for large request payloads" do
    large_body = "x" * 1200
    request = RSIP::Message::MessageHelper.build_message(
      "sip:bob@example.com",
      :body => large_body,
      :from => "<sip:alice@example.com>;tag=1",
      :to => "<sip:bob@example.com>",
      :call_id => "msg-large@example.com",
      :cseq => 2
    )

    manager.select_transport(request).should == :tcp
  end

  it "stamps Via and sends over selected transport" do
    request = RSIP::Message::MessageHelper.build_message(
      "sip:bob@example.com",
      :body => "hi",
      :from => "<sip:alice@example.com>;tag=1",
      :to => "<sip:bob@example.com>",
      :call_id => "msg-send@example.com",
      :cseq => 3
    )

    result = manager.send_request(request, :transport => :udp)

    result[:transport].should == :udp
    udp.calls.length.should == 1
    sent_payload = udp.calls.first[:payload]
    sent_payload.should include("Via: SIP/2.0/UDP proxy.example.com:5060;branch=z9hG4bK")
  end

  it "dispatches inbound response to transaction layer match_client" do
    raw = "SIP/2.0 200 OK\r\nVia: SIP/2.0/UDP proxy.example.com:5060;branch=z9hG4bKresp1\r\nFrom: <sip:alice@example.com>;tag=1\r\nTo: <sip:bob@example.com>;tag=2\r\nCall-ID: resp-1@example.com\r\nCSeq: 1 OPTIONS\r\nContent-Length: 0\r\n\r\n"

    result = manager.receive_inbound(raw)

    result[:transaction].should == :client_txn
    txn.matched_client.should be_a(RSIP::Message::SIPResponse)
  end

  it "adds received/rport on inbound request and dispatches to match_server" do
    raw = "OPTIONS sip:bob@example.com SIP/2.0\r\nVia: SIP/2.0/UDP ua.example.com:5060;branch=z9hG4bKreq1;rport\r\nFrom: <sip:alice@example.com>;tag=1\r\nTo: <sip:bob@example.com>\r\nCall-ID: req-1@example.com\r\nCSeq: 1 OPTIONS\r\nContent-Length: 0\r\n\r\n"

    result = manager.receive_inbound(raw, :source_host => "198.51.100.10", :source_port => 5090)

    result[:transaction].should == :server_txn
    via_value = result[:message].headers_by_key("via").first.value
    via_value.should include("received=198.51.100.10")
    via_value.should include("rport=5090")
  end
end
