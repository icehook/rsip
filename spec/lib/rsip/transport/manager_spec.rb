require "spec_helper"
require "rsip/transport"
require "rsip/transport/manager"
require "rsip/transport/websocket"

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

  describe "URI transport selection" do
    let(:tls) { FakeTCPTransport.new }
    let(:wss) { FakeTCPTransport.new }
    let(:secure_manager) do
      described_class.new(:udp => udp, :tcp => tcp, :tls => tls, :wss => wss)
    end

    def request_for(uri)
      RSIP::Message.parse("OPTIONS #{uri} SIP/2.0\r\nContent-Length: 0\r\n\r\n")
    end

    it "uses configured TLS and port 5061 by default for sips" do
      result = secure_manager.send_request(request_for("sips:bob@example.com"))

      result[:transport].should == :tls
      tls.calls.first.should include(:host => "example.com", :port => 5061)
      tls.calls.first[:payload].should include("Via: SIP/2.0/TLS ")
      udp.calls.should be_empty
    end

    it "requires the selected secure transport to be configured" do
      request = request_for("sips:bob@example.com")

      -> { manager.select_transport(request) }.should raise_error(RSIP::SIPError, /not configured: tls/)
      -> { manager.send_request(request) }.should raise_error(RSIP::SIPError, /not configured: tls/)
      udp.calls.should be_empty
      tcp.calls.should be_empty
    end

    it "rejects an explicit cleartext option for sips" do
      request = request_for("sips:bob@example.com;transport=tls")

      -> { secure_manager.send_request(request, :transport => :udp) }
        .should raise_error(RSIP::SIPError, /requires a secure transport/)
      udp.calls.should be_empty
    end

    it "rejects a cleartext URI transport even with a secure option" do
      request = request_for("sips:bob@example.com;Transport=TCP")

      -> { secure_manager.send_request(request, :transport => :tls) }
        .should raise_error(RSIP::SIPError, /requires a secure transport/)
      tcp.calls.should be_empty
      tls.calls.should be_empty
    end

    it "selects an explicit URI transport and preserves its explicit port" do
      request = request_for("sip:bob@example.com:5070;transport=TCP")
      result = manager.send_request(request)

      result[:transport].should == :tcp
      tcp.calls.first.should include(:host => "example.com", :port => 5070)
    end

    it "honors an explicitly selected secure WSS transport" do
      request = request_for("sips:bob@example.com;transport=wss")
      result = secure_manager.send_request(request)

      result[:transport].should == :wss
      wss.calls.first.should include(:host => "example.com", :port => 443)
      wss.calls.first[:payload].should include("Via: SIP/2.0/WSS ")
    end

    it "sends through the built-in WSS transport at its configured endpoint" do
      payloads = []
      client = double
      allow(client).to receive(:write) { |payload| payloads << payload }
      endpoint = "wss://edge.example.com:8443/sip"
      websocket = RSIP::Transport::WebSocket.new(endpoint, :client_factory => ->(_url) { client })
      websocket_manager = described_class.new(:wss => websocket)

      result = websocket_manager.send_request(request_for("sips:bob@example.com"), :transport => :wss)

      result.should include(:transport => :wss, :host => "edge.example.com", :port => 8443)
      payloads.first.should include("Via: SIP/2.0/WSS ")
    end

    it "requires a secure URL for the built-in WSS transport" do
      websocket = RSIP::Transport::WebSocket.new("ws://edge.example.com/sip")
      websocket_manager = described_class.new(:wss => websocket)

      -> { websocket_manager.send_request(request_for("sips:bob@example.com"), :transport => :wss) }
        .should raise_error(RSIP::SIPError, /requires a wss:\/\//)
    end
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
