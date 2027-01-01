require "spec_helper"

# Fault handling at the transaction layer and FSM seams: malformed matching
# inputs, late and duplicate messages in terminal states.
describe RSIP::Transaction::Layer do
  subject(:layer) { described_class.new }

  let(:request) do
    RSIP::Message.parse(
      "REGISTER sip:example.com SIP/2.0\r\n" \
      "Via: SIP/2.0/UDP client.example.com;branch=z9hG4bK-layer-test\r\n" \
      "From: <sip:alice@example.com>;tag=from-tag\r\n" \
      "To: <sip:alice@example.com>\r\n" \
      "Call-ID: layer-test@example.com\r\n" \
      "CSeq: 1 REGISTER\r\n" \
      "Max-Forwards: 70\r\n" \
      "Content-Length: 0\r\n\r\n"
    )
  end

  describe "#match_server with malformed requests" do
    it "returns nil for a request with no Via header" do
      no_via = RSIP::Message.parse(
        request.serialize.sub(/^Via: .+\r\n/, "")
      )

      expect(layer.match_server(no_via)).to be_nil
    end

    it "returns nil for a request with a Via header but no branch parameter" do
      no_branch = RSIP::Message.parse(
        request.serialize.sub(";branch=z9hG4bK-layer-test", "")
      )

      expect(layer.match_server(no_branch)).to be_nil
    end

    it "does not raise for a request with no CSeq header" do
      no_cseq = RSIP::Message.parse(
        request.serialize.sub(/^CSeq: .+\r\n/, "")
      )

      expect { layer.match_server(no_cseq) }.not_to raise_error
      expect(layer.match_server(no_cseq)).to be_nil
    end
  end

  describe "#match_client with malformed responses" do
    it "returns nil for a response with no Via header" do
      tx = layer.create_client(request)
      response = RSIP::Message.parse(
        "SIP/2.0 200 OK\r\n" \
        "From: <sip:alice@example.com>;tag=from-tag\r\n" \
        "To: <sip:alice@example.com>;tag=to-tag\r\n" \
        "Call-ID: layer-test@example.com\r\n" \
        "CSeq: 1 REGISTER\r\n" \
        "Content-Length: 0\r\n\r\n"
      )

      expect(tx).to be
      expect(layer.match_client(response)).to be_nil
    end

    it "returns nil for a response with no CSeq header" do
      tx = layer.create_client(request)
      response = RSIP::Message.parse(
        "SIP/2.0 200 OK\r\n" \
        "Via: SIP/2.0/UDP client.example.com;branch=z9hG4bK-layer-test\r\n" \
        "From: <sip:alice@example.com>;tag=from-tag\r\n" \
        "To: <sip:alice@example.com>;tag=to-tag\r\n" \
        "Call-ID: layer-test@example.com\r\n" \
        "Content-Length: 0\r\n\r\n"
      )

      expect(tx).to be
      expect(layer.match_client(response)).to be_nil
    end
  end
end
