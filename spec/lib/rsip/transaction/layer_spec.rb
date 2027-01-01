# frozen_string_literal: true

require "spec_helper"

INVITE_200_MSG = [
  "SIP/2.0 200 OK",
  "Via: SIP/2.0/UDP pc33.atlanta.com;branch=z9hG4bKinvite001",
  "To: Alice <sip:alice@atlanta.com>;tag=999",
  "From: Alice <sip:alice@atlanta.com>;tag=123",
  "Call-ID: callid-invite@pc33.atlanta.com",
  "CSeq: 1 INVITE",
  "Content-Length: 0",
  "",
  ""
].join("\r\n")

CANCEL_200_MSG = [
  "SIP/2.0 200 OK",
  "Via: SIP/2.0/UDP pc33.atlanta.com;branch=z9hG4bKinvite001",
  "To: Alice <sip:alice@atlanta.com>;tag=999",
  "From: Alice <sip:alice@atlanta.com>;tag=123",
  "Call-ID: callid-invite@pc33.atlanta.com",
  "CSeq: 1 CANCEL",
  "Content-Length: 0",
  "",
  ""
].join("\r\n")

describe RSIP::Transaction::Layer do
  # ---------------------------------------------------------------------------
  # Helpers
  # ---------------------------------------------------------------------------

  REGISTER_MSG = [
    "REGISTER sip:example.com SIP/2.0",
    "Via: SIP/2.0/UDP pc33.atlanta.com;branch=z9hG4bK776asdhds",
    "Max-Forwards: 70",
    "To: Bob <sip:bob@biloxi.com>",
    "From: Bob <sip:bob@biloxi.com>;tag=456248",
    "Call-ID: 843817637684230998sdasdh09a3ugldkasaghgfl@pc33.atlanta.com",
    "CSeq: 1 REGISTER",
    "Content-Length: 0",
    "",
    ""
  ].join("\r\n")

  INVITE_MSG = [
    "INVITE sip:bob@biloxi.com SIP/2.0",
    "Via: SIP/2.0/UDP pc33.atlanta.com;branch=z9hG4bKinvite001",
    "Max-Forwards: 70",
    "To: Bob <sip:bob@biloxi.com>",
    "From: Alice <sip:alice@atlanta.com>;tag=123",
    "Call-ID: callid-invite@pc33.atlanta.com",
    "CSeq: 1 INVITE",
    "Content-Length: 0",
    "",
    ""
  ].join("\r\n")

  REGISTER_200_MSG = [
    "SIP/2.0 200 OK",
    "Via: SIP/2.0/UDP pc33.atlanta.com;branch=z9hG4bK776asdhds",
    "To: Bob <sip:bob@biloxi.com>;tag=2493k59kd",
    "From: Bob <sip:bob@biloxi.com>;tag=456248",
    "Call-ID: 843817637684230998sdasdh09a3ugldkasaghgfl@pc33.atlanta.com",
    "CSeq: 1 REGISTER",
    "Content-Length: 0",
    "",
    ""
  ].join("\r\n")

  UNMATCHED_200_MSG = [
    "SIP/2.0 200 OK",
    "Via: SIP/2.0/UDP pc33.atlanta.com;branch=z9hG4bKNOSUCHTXN",
    "To: Bob <sip:bob@biloxi.com>;tag=xyz",
    "From: Bob <sip:bob@biloxi.com>;tag=456248",
    "Call-ID: some-other-call-id@pc33.atlanta.com",
    "CSeq: 1 OPTIONS",
    "Content-Length: 0",
    "",
    ""
  ].join("\r\n")

  def parse_request(raw)
    RSIP::Message.parse(raw)
  end

  def parse_response(raw)
    RSIP::Message.parse(raw)
  end

  let(:layer)            { described_class.new }
  let(:register_req)     { parse_request(REGISTER_MSG) }
  let(:invite_req)       { parse_request(INVITE_MSG) }
  let(:register_200)     { parse_response(REGISTER_200_MSG) }
  let(:unmatched_200)    { parse_response(UNMATCHED_200_MSG) }

  # ---------------------------------------------------------------------------
  # 1. create_client – REGISTER → NonInviteClient
  # ---------------------------------------------------------------------------
  describe "#create_client" do
    it "stores and returns a NonInviteClient for a REGISTER request" do
      sm = layer.create_client(register_req, transport: :udp)
      expect(sm).to be_a(RSIP::Transaction::NonInviteClient)
      expect(layer.active_count).to eq(1)
    end

    # -------------------------------------------------------------------------
    # 2. create_client – INVITE → InviteClient
    # -------------------------------------------------------------------------
    it "stores and returns an InviteClient for an INVITE request" do
      sm = layer.create_client(invite_req, transport: :udp)
      expect(sm).to be_a(RSIP::Transaction::InviteClient)
      expect(layer.active_count).to eq(1)
    end

    # -------------------------------------------------------------------------
    # 5. create_client raises SIPError on duplicate
    # -------------------------------------------------------------------------
    it "raises RSIP::SIPError if a transaction with the same ID already exists" do
      layer.create_client(register_req, transport: :udp)
      expect { layer.create_client(register_req, transport: :udp) }
        .to raise_error(RSIP::SIPError, /Transaction already exists/)
    end
  end

  # ---------------------------------------------------------------------------
  # 3. create_server – REGISTER → NonInviteServer
  # ---------------------------------------------------------------------------
  describe "#create_server" do
    it "stores and returns a NonInviteServer for a REGISTER request" do
      sm = layer.create_server(register_req, transport: :udp)
      expect(sm).to be_a(RSIP::Transaction::NonInviteServer)
      expect(layer.active_count).to eq(1)
    end

    # -------------------------------------------------------------------------
    # 4. create_server – INVITE → InviteServer
    # -------------------------------------------------------------------------
    it "stores and returns an InviteServer for an INVITE request" do
      sm = layer.create_server(invite_req, transport: :udp)
      expect(sm).to be_a(RSIP::Transaction::InviteServer)
      expect(layer.active_count).to eq(1)
    end

    it "raises RSIP::SIPError if a transaction with the same ID already exists" do
      layer.create_server(register_req, transport: :udp)
      expect { layer.create_server(register_req, transport: :udp) }
        .to raise_error(RSIP::SIPError, /Transaction already exists/)
    end
  end

  # ---------------------------------------------------------------------------
  # 6. match_client – found
  # ---------------------------------------------------------------------------
  describe "#match_client" do
    it "finds the transaction matching a response's Via branch + CSeq method" do
      sm = layer.create_client(register_req, transport: :udp)
      expect(layer.match_client(register_200)).to eq(sm)
    end

    # -------------------------------------------------------------------------
    # 7. match_client – not found
    # -------------------------------------------------------------------------
    it "returns nil for a response whose branch doesn't match any transaction" do
      layer.create_client(register_req, transport: :udp)
      expect(layer.match_client(unmatched_200)).to be_nil
    end
  end

  # ---------------------------------------------------------------------------
  # 8. match_server – found
  # ---------------------------------------------------------------------------
  describe "#match_server" do
    it "finds the transaction matching a request's transaction ID" do
      sm = layer.create_server(register_req, transport: :udp)
      expect(layer.match_server(register_req)).to eq(sm)
    end

    # -------------------------------------------------------------------------
    # 9. match_server – not found
    # -------------------------------------------------------------------------
    it "returns nil for an unknown request" do
      expect(layer.match_server(register_req)).to be_nil
    end
  end

  # ---------------------------------------------------------------------------
  describe "transaction matching" do
    let(:cancel_req) do
      parse_request(INVITE_MSG.sub(/\AINVITE/, "CANCEL").sub("CSeq: 1 INVITE", "CSeq: 1 CANCEL"))
    end
    let(:ack_req) { parse_request(INVITE_MSG.sub(/\AINVITE/, "ACK").sub("CSeq: 1 INVITE", "CSeq: 1 ACK")) }

    it "matches only the receiving side of each transaction" do
      client = layer.create_client(register_req)
      expect(layer.match_server(register_req)).to be_nil
      server = layer.create_server(register_req)
      expect(layer.match_client(register_200)).to equal(client)
      expect(layer.match_server(register_req)).to equal(server)
    end

    it "does not match responses to a server transaction" do
      layer.create_server(register_req)
      expect(layer.match_client(register_200)).to be_nil
    end

    it "matches CANCEL responses to the CANCEL client transaction independently of INVITE" do
      invite_client = layer.create_client(invite_req)
      cancel_client = layer.create_client(cancel_req)

      expect(cancel_req.transaction_id).to eq(invite_req.transaction_id)
      expect(layer.match_client(parse_response(CANCEL_200_MSG))).to equal(cancel_client)
      expect(layer.match_client(register_200)).to be_nil
      expect(layer.match_client(parse_response(INVITE_200_MSG))).to equal(invite_client)
    end

    it "matches CANCEL retransmissions to CANCEL and ACK requests to INVITE" do
      invite_server = layer.create_server(invite_req)

      expect(layer.match_server(cancel_req)).to be_nil
      cancel_server = layer.create_server(cancel_req)
      expect(layer.match_server(cancel_req)).to equal(cancel_server)
      expect(layer.match_server(ack_req)).to equal(invite_server)
    end
  end

  # ---------------------------------------------------------------------------
  # 10. remove + active_count
  # ---------------------------------------------------------------------------
  describe "#remove" do
    it "deletes a transaction and decrements active_count" do
      layer.create_client(register_req, transport: :udp)
      txn_id = "client:#{register_req.transaction_id}"
      expect { layer.remove(txn_id) }.to change { layer.active_count }.from(1).to(0)
    end

    it "can remove one side using its registry key without removing the other" do
      layer.create_client(register_req)
      server = layer.create_server(register_req)
      layer.remove("client:#{register_req.transaction_id}")

      expect(layer.match_client(register_200)).to be_nil
      expect(layer.match_server(register_req)).to equal(server)
    end

    it "is a no-op when the transaction ID is not present" do
      expect { layer.remove("no-such-id") }.not_to raise_error
    end
  end

  # ---------------------------------------------------------------------------
  # 11. active_count – fresh layer
  # ---------------------------------------------------------------------------
  describe "#active_count" do
    it "returns 0 for a fresh layer" do
      expect(layer.active_count).to eq(0)
    end
  end

  # ---------------------------------------------------------------------------
  # 12. transaction_ids
  # ---------------------------------------------------------------------------
  describe "#transaction_ids" do
    it "returns all current transaction ID keys" do
      layer.create_client(register_req, transport: :udp)
      layer.create_client(invite_req, transport: :udp)
      ids = layer.transaction_ids
      expect(ids).to contain_exactly("client:#{register_req.transaction_id}", "client:#{invite_req.transaction_id}")
    end

    it "returns an empty array for a fresh layer" do
      expect(layer.transaction_ids).to eq([])
    end
  end
end
