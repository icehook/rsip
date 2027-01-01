require "spec_helper"

# Ticket #60: header round-trip reconstruction from to_h.
#
# Contract: a SIP message's to_h export must carry enough header state to
# reconstruct header objects whose serialization reproduces the original wire
# format. The parsed-value export alone is lossy (drops display names, header
# params, compact forms), so to_h carries the raw header lines alongside the
# parsed values, and from_h rebuilds from them.
RSpec.describe "Message to_h / from_h header round-trip" do
  let(:raw_request) do
    "INVITE sip:12125551213@example.com SIP/2.0\r\n" \
      "Via: SIP/2.0/UDP client.example.com;branch=z9hG4bK-test\r\n" \
      "v: SIP/2.0/UDP second.example.com;branch=z9hG4bK-2\r\n" \
      "From: \"Alice\" <sip:12125551212@example.com>;tag=from-tag\r\n" \
      "To: <sip:12125551213@example.com>\r\n" \
      "Call-ID: rt@example.com\r\n" \
      "CSeq: 1 INVITE\r\n" \
      "l: 24\r\n" \
      "Content-Type: application/sdp\r\n" \
      "\r\n" \
      "v=0\r\no=- 1 1 IN IP4\r\n"
  end

  let(:raw_response) do
    "SIP/2.0 200 OK\r\n" \
      "Via: SIP/2.0/UDP client.example.com;branch=z9hG4bK-test\r\n" \
      "From: <sip:12125551212@example.com>;tag=from-tag\r\n" \
      "To: <sip:12125551213@example.com>;tag=to-tag\r\n" \
      "Call-ID: rt@example.com\r\n" \
      "CSeq: 1 INVITE\r\n" \
      "Content-Length: 0\r\n\r\n"
  end

  it "to_h carries raw header lines for a request" do
    request = RSIP::Message.parse(raw_request)
    headers_export = request.to_h["headers"]

    expect(headers_export).to include("_raw")
    raw_lines = headers_export["_raw"]
    expect(raw_lines).to include("From: \"Alice\" <sip:12125551212@example.com>;tag=from-tag")
    expect(raw_lines).to include("v: SIP/2.0/UDP second.example.com;branch=z9hG4bK-2")
  end

  it "to_h still exposes parsed values unchanged" do
    request = RSIP::Message.parse(raw_request)
    headers_export = request.to_h["headers"]

    expect(headers_export["cseq"]).to eq("seq" => 1, "method" => "INVITE")
    expect(headers_export["via"]).to be_an(Array)
  end

  it "to_h carries raw header lines for a response" do
    response = RSIP::Message.parse(raw_response)

    expect(response.to_h["headers"]).to include("_raw")
  end

  it "from_h rebuilds a request whose headers serialize to the original lines" do
    request = RSIP::Message.parse(raw_request)
    h = JSON.parse(JSON.dump(request.to_h))

    rebuilt = RSIP::Message.from_h(h)

    expect(rebuilt).to be_a(RSIP::Message::SIPRequest)
    expect(rebuilt.headers_by_key("from").first.serialize)
      .to eq("From: \"Alice\" <sip:12125551212@example.com>;tag=from-tag")
    expected_via = [
      "Via: SIP/2.0/UDP client.example.com;branch=z9hG4bK-test",
      "v: SIP/2.0/UDP second.example.com;branch=z9hG4bK-2"
    ]
    expect(rebuilt.headers_by_key("via").map(&:serialize)).to eq(expected_via)
    expect(rebuilt.headers_by_key("content-length").first.serialize)
      .to eq("l: 24")
  end

  it "from_h round-trips through JSON and reproduces wire format for a request" do
    request = RSIP::Message.parse(raw_request)
    h = JSON.parse(JSON.dump(request.to_h))

    rebuilt = RSIP::Message.from_h(h)

    expect(rebuilt.serialize).to eq(raw_request)
    expect(rebuilt.method).to eq("INVITE")
    expect(rebuilt.request_uri.to_h).to eq(request.request_uri.to_h)
  end

  it "from_h round-trips through JSON and reproduces wire format for a response" do
    response = RSIP::Message.parse(raw_response)
    h = JSON.parse(JSON.dump(response.to_h))

    rebuilt = RSIP::Message.from_h(h)

    expect(rebuilt.serialize).to eq(raw_response)
    expect(rebuilt.status_code).to eq(200)
  end

  it "exports carry a version key per the serialization contract" do
    expect(RSIP::Message.parse(raw_request).to_h["version_key"]).to eq(1)
    expect(RSIP::Message.parse(raw_response).to_h["version_key"]).to eq(1)
  end

  it "reconstructs a response body that equals the last header value" do
    # A body whose text is exactly the last header's value would let a
    # serialization heuristic that skips appending when the serialized output
    # already ends with the body text silently drop the body. The framing must
    # be explicit, not guessed from the tail of the message.
    body = "0"
    raw = "SIP/2.0 200 OK\r\n" \
          "Via: SIP/2.0/UDP client.example.com;branch=z9hG4bK-test\r\n" \
          "Call-ID: rt@example.com\r\n" \
          "CSeq: 1 INVITE\r\n" \
          "Content-Length: 1\r\n" \
          "\r\n" \
          "#{body}"
    response = RSIP::Message.parse(raw)
    h = JSON.parse(JSON.dump(response.to_h))

    rebuilt = RSIP::Message.from_h(h)

    expect(rebuilt.serialize).to eq(raw)
    expect(rebuilt.body).to eq(body)
  end

  # Binary bodies are not JSON-native, so to_h base64-encodes them under a
  # "body_encoding" marker key; from_h decodes back to byte-identical wire
  # format. UTF-8-safe bodies keep the plain string with no marker.
  it "to_h base64-encodes a binary body and from_h restores it" do
    raw = "SIP/2.0 200 OK\r\n" \
          "Call-ID: rt@example.com\r\n" \
          "CSeq: 1 INVITE\r\n" \
          "Content-Length: 2\r\n" \
          "\r\n" \
          "\x00\xff".b
    response = RSIP::Message.parse(raw)

    h = response.to_h
    expect(h["body_encoding"]).to eq("base64")
    # Literal base64 of bytes 00 ff, so a wrong encoding cannot pass.
    expect(h["body"]).to eq("AP8=")

    exported = JSON.parse(JSON.dump(h))
    rebuilt = RSIP::Message.from_h(exported)

    expect(rebuilt.serialize).to eq(raw)
    expect(rebuilt.body.bytes).to eq([0, 255])
  end

  it "keeps a multibyte UTF-8 body plain with no marker" do
    body = "caf\u00E9 \u00FCber"
    raw = "INVITE sip:b@example.com SIP/2.0\r\n" \
          "Content-Type: text/plain\r\n" \
          "Content-Length: #{body.bytesize}\r\n" \
          "\r\n" \
          "#{body}"
    request = RSIP::Message.parse(raw)

    h = request.to_h
    expect(h["body_encoding"]).to be_nil
    expect(h["body"]).to eq(body)

    rebuilt = RSIP::Message.from_h(JSON.parse(JSON.dump(h)))

    expect(rebuilt.serialize).to eq(raw)
    expect(rebuilt.body).to eq(body)
  end

  it "reconstructs a response body that contains an embedded newline" do
    body = "v=0\r\no=- 1 1 IN IP4\r\n"
    raw = "SIP/2.0 200 OK\r\n" \
          "Call-ID: rt@example.com\r\n" \
          "CSeq: 1 INVITE\r\n" \
          "Content-Type: application/sdp\r\n" \
          "Content-Length: #{body.bytesize}\r\n" \
          "\r\n" \
          "#{body}"
    response = RSIP::Message.parse(raw)
    h = JSON.parse(JSON.dump(response.to_h))

    rebuilt = RSIP::Message.from_h(h)

    expect(rebuilt.serialize).to eq(raw)
    expect(rebuilt.body).to eq(body)
  end
end
