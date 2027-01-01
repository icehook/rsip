require "spec_helper"

# AGENTS.md Redis-ready serialization contract: to_h exports full state with
# String keys, JSON-native values, and a version key; the constructor must
# accept the same Hash shape so serialized state can be stored and rebuilt.
#
# Limitation: the rebuild tests reconstruct heading state (method, request
# URI, version) from the to_h export, but headers from the original parsed
# objects. Header objects have no from_h, so header export fidelity is not
# proven here; to_h exports headers as parsed_value.to_plain only.
RSpec.describe "Message to_h serialization round-trip" do
  let(:raw_request) do
    "INVITE sip:12125551213@example.com SIP/2.0\r\n" \
      "Via: SIP/2.0/UDP client.example.com;branch=z9hG4bK-test\r\n" \
      "From: <sip:12125551212@example.com>;tag=from-tag\r\n" \
      "To: <sip:12125551213@example.com>\r\n" \
      "Call-ID: roundtrip@example.com\r\n" \
      "CSeq: 1 INVITE\r\n" \
      "Max-Forwards: 70\r\n" \
      "Content-Type: application/sdp\r\n" \
      "Content-Length: 24\r\n" \
      "\r\n" \
      "v=0\r\no=- 1 1 IN IP4\r\n"
  end

  let(:raw_response) do
    "SIP/2.0 200 OK\r\n" \
      "Via: SIP/2.0/UDP client.example.com;branch=z9hG4bK-test\r\n" \
      "From: <sip:12125551212@example.com>;tag=from-tag\r\n" \
      "To: <sip:12125551213@example.com>;tag=to-tag\r\n" \
      "Call-ID: roundtrip@example.com\r\n" \
      "CSeq: 1 INVITE\r\n" \
      "Content-Length: 0\r\n\r\n"
  end

  def assert_round_trip(message)
    h = message.to_h
    json = JSON.dump(h)

    # Contract: String keys and JSON-native values throughout.
    expect(json).to be_a(String)
    parsed_back = JSON.parse(json)
    expect(parsed_back).to eq(h)

    h
  end

  it "exports a JSON-safe Hash with String keys for a request" do
    request = RSIP::Message.parse(raw_request)
    h = assert_round_trip(request)

    expect(h).to be_a(Hash)
    expect(h.keys).to all(be_a(String))
  end

  it "exports a JSON-safe Hash with String keys for a response" do
    response = RSIP::Message.parse(raw_response)
    h = assert_round_trip(response)

    expect(h).to be_a(Hash)
    expect(h.keys).to all(be_a(String))
  end

  it "rebuilds a request from heading and headers and reproduces wire format" do
    request = RSIP::Message.parse(raw_request)
    heading = request.heading
    headers = request.headers

    rebuilt = RSIP::Message::SIPRequest.new(request.data, heading, headers)

    expect(rebuilt.method).to eq(request.method)
    expect(rebuilt.serialize).to eq(raw_request)
  end

  it "rebuilds a response from heading and headers and reproduces wire format" do
    response = RSIP::Message.parse(raw_response)
    rebuilt = RSIP::Message::SIPResponse.new(response.data, response.heading, response.headers)

    expect(rebuilt.status).to eq(response.status)
    expect(rebuilt.serialize).to eq(raw_response)
  end

  it "rebuilds a request from a to_h export of heading data" do
    request = RSIP::Message.parse(raw_request)
    h = request.to_h

    # from_h-equivalent: the constructor accepts the exported shape for the
    # heading portion, so Redis-stored state can rebuild the object.
    rebuilt = RSIP::Message::SIPRequest.new(
      nil,
      { "method" => h["method"], "uri" => h["request_uri"],
        "version" => h["version"] },
      request.headers
    )

    expect(rebuilt.method).to eq("INVITE")
    expect(rebuilt.request_uri.to_h).to eq(request.request_uri.to_h)
  end
end
