require "spec_helper"

include RSIP::Message

describe RSIP::Message::PrivacyService do
  def privacy_values(headers)
    headers.find { |h| h.key.to_s.downcase == "privacy" }&.value
  end

  def request_with(headers)
    SIPRequest.build("INVITE", "sip:bob@example.com", "2.0", headers, nil)
  end

  def response_with(headers)
    SIPResponse.build("2.0", 200, headers)
  end

  def headers_of(result)
    result["message"].headers
  end

  # RFC 3323 Section 5: if the Privacy header carries 'none', a privacy service
  # MUST NOT perform any privacy function and MUST NOT remove or modify the
  # Privacy header.
  it "does nothing when the message requests none" do
    message = request_with(
      [
        Header.parse_line("Privacy: none"),
        Header.parse_line("Via: SIP/2.0/UDP 192.0.2.10;branch=z9hG4bK1")
      ]
    )

    result = PrivacyService.apply(message, contact_uri: "sip:anon@service.example.com")

    expect(result["applied"]).to eq([])
    expect(result["deferred"]).to eq([])
    expect(result["failed"]).to eq(false)
    expect(headers_of(result).map(&:value)).to eq(["none", "SIP/2.0/UDP 192.0.2.10;branch=z9hG4bK1", "0"])
  end

  # RFC 3323 Section 5: a level this service supports but cannot perform must be
  # reported, not silently dropped while the header keeps it.
  it "reports supported levels it does not perform as deferred" do
    message = request_with(
      [
        Header.parse_line("Privacy: id;header"),
        Header.parse_line("Via: SIP/2.0/UDP 192.0.2.10;branch=z9hG4bK1")
      ]
    )

    result = PrivacyService.apply(
      message,
      :contact_uri => "sip:anon@service.example.com",
      :supported => %w[id header]
    )

    expect(result["applied"]).to eq(["header"])
    expect(result["deferred"]).to eq(["id"])
  end

  # RFC 3323 Section 5: only performed levels are removed on forwarding.
  it "forwards the declared but unapplied level without changing the request URI" do
    original = RSIP::Message.parse(INVITE.sub("\r\n", "\r\nPrivacy: id;header\r\n"))

    result = PrivacyService.apply(
      original,
      :contact_uri => "sip:anon@service.example.com",
      :supported => %w[id header]
    )
    reparsed = RSIP::Message.parse(result["message"].serialize)

    expect(reparsed).to be_a(SIPRequest)
    expect(reparsed.headers_by_key("privacy").map(&:value)).to eq(["id"])
    expect(reparsed.request_uri.full).to eq(original.request_uri.full)
  end

  # RFC 3323 Section 4.2: 'none' cannot be combined with other priv-values, so
  # a malformed list must not bypass the critical check.
  it "honours critical when a malformed list mixes none with another level" do
    message = request_with([Header.parse_line("Privacy: none"), Header.parse_line("Privacy: id;critical")])

    result = PrivacyService.apply(message, contact_uri: "sip:anon@service.example.com")

    expect(result["failed"]).to eq(true)
    expect(result["unsupported"]).to eq(["id"])
  end

  # RFC 3323 Section 5.1: header privacy removes the Via and Record-Route
  # headers added before the service, adds a single Via representing the
  # service, and replaces the Contact value with a URI that dereferences to it.
  it "strips routing headers and replaces the Contact value across compact and long names" do
    message = request_with(
      [
        Header.parse_line("Privacy: header;session"),
        Header.parse_line("V: SIP/2.0/UDP 192.0.2.10;branch=z9hG4bK1"),
        Header.parse_line("Via: SIP/2.0/UDP proxy.example.com;branch=z9hG4bK0"),
        Header.parse_line("Record-Route: <sip:proxy.example.com;lr>"),
        Header.parse_line("M: <sip:alice@192.0.2.10>"),
        Header.parse_line("Contact: <sip:alice@192.0.2.11>")
      ]
    )

    result = PrivacyService.apply(
      message,
      contact_uri: "sip:anon@service.example.com",
      via: "SIP/2.0/UDP service.example.com;branch=z9hG4bK2"
    )
    sanitized = result["message"]

    expect(sanitized.headers_by_key("record-route")).to be_empty
    expect(sanitized.headers_by_key("via").map(&:value)).to eq(["SIP/2.0/UDP service.example.com;branch=z9hG4bK2"])
    expect(sanitized.headers_by_key("contact").map(&:value)).to eq(["<sip:anon@service.example.com>"])
  end

  # RFC 3323 Section 5.1 expects the service to add its own Via. When it has
  # none to add, keeping the first Via keeps the request answerable.
  it "keeps the first Via when the service supplies none" do
    message = request_with(
      [
        Header.parse_line("Privacy: header"),
        Header.parse_line("Via: SIP/2.0/UDP 192.0.2.10;branch=z9hG4bK1"),
        Header.parse_line("Via: SIP/2.0/UDP proxy.example.com;branch=z9hG4bK0")
      ]
    )

    result = PrivacyService.apply(message, contact_uri: "sip:anon@service.example.com")

    vias = headers_of(result).select { |header| header.key.to_s.downcase == "via" }
    expect(vias.map(&:value)).to eq(["SIP/2.0/UDP 192.0.2.10;branch=z9hG4bK1"])
  end

  # RFC 3323 Section 5.1: no Via stripping is required when handling responses,
  # while the Contact value is still replaced.
  it "keeps routing headers for a response but still replaces Contact" do
    message = response_with(
      [
        Header.parse_line("Privacy: header"),
        Header.parse_line("Via: SIP/2.0/UDP service.example.com;branch=z9hG4bK2"),
        Header.parse_line("Contact: <sip:alice@192.0.2.10>")
      ]
    )

    result = PrivacyService.apply(message, contact_uri: "sip:anon@service.example.com")
    headers = headers_of(result)

    expect(result["message"]).to be_a(SIPResponse)
    expect(headers.find { |h| h.key.to_s.downcase == "via" }.value).to eq("SIP/2.0/UDP service.example.com;branch=z9hG4bK2")
    expect(headers.find { |h| h.key.to_s.downcase == "contact" }.value).to eq("<sip:anon@service.example.com>")
  end

  # RFC 3323 Section 5: the service removes each level it performs from every
  # Privacy header so a later service does not repeat the work. Each header keeps
  # its own 'critical' token, which names no level of its own.
  it "removes the applied level from every Privacy header without losing critical" do
    message = request_with(
      [
        Header.parse_line("Privacy: header;critical"),
        Header.parse_line("Privacy: session;header"),
        Header.parse_line("Proxy-Require: privacy"),
        Header.parse_line("Contact: <sip:alice@192.0.2.10>")
      ]
    )

    result = PrivacyService.apply(message, contact_uri: "sip:anon@service.example.com", supported: %w[header session])

    expect(result["applied"]).to eq(["header"])
    expect(result["message"].headers_by_key("privacy").map(&:value)).to eq(["session"])
    expect(result["deferred"]).to eq(["session"])
    # RFC 3323 Section 5: performing a level also removes the option tag from
    # Proxy-Require, which had nothing else in it.
    expect(result["message"].headers_by_key("proxy-require")).to be_empty
  end

  # RFC 3323 Section 5: when the last non-critical priv-value is removed the
  # whole Privacy header MUST go, and a request MUST lose the 'privacy'
  # option-tag from Proxy-Require.
  it "drops the Privacy header and the privacy option-tag when nothing remains" do
    message = request_with(
      [
        Header.parse_line("Privacy: header"),
        Header.parse_line("Proxy-Require: privacy, path"),
        Header.parse_line("Contact: <sip:alice@192.0.2.10>")
      ]
    )

    result = PrivacyService.apply(message, contact_uri: "sip:anon@service.example.com")
    headers = headers_of(result)

    expect(privacy_values(headers)).to be_nil
    expect(headers.find { |h| h.key.to_s.downcase == "proxy-require" }.value).to eq("path")
  end

  # RFC 3323 Section 5: 'critical' makes an unsupported level a hard failure,
  # so the service reports it instead of processing the message.
  it "reports failure when critical is present with an unsupported level" do
    message = request_with(
      [
        Header.parse_line("Privacy: session;critical"),
        Header.parse_line("Contact: <sip:alice@192.0.2.10>")
      ]
    )

    result = PrivacyService.apply(message, contact_uri: "sip:anon@service.example.com")

    expect(result["failed"]).to eq(true)
    expect(result["unsupported"]).to eq(["session"])
    expect(headers_of(result).map(&:value)).to eq(["session;critical", "<sip:alice@192.0.2.10>", "0"])
  end

  # RFC 3323 Section 5.1: the message the service returns is the object that
  # goes on the wire, because SIPRequest#serialize replays the bytes captured
  # at parse time. The input message is left alone.
  it "returns a rebuilt request without the stripped headers and leaves the input untouched" do
    raw = "INVITE sip:b@example.com SIP/2.0\r\n" \
          "Via: SIP/2.0/UDP 192.0.2.10;branch=z9hG4bK1\r\n" \
          "From: <sip:alice@example.com>;tag=a1\r\n" \
          "To: <sip:b@example.com>\r\n" \
          "Call-ID: p1@example.com\r\n" \
          "CSeq: 1 INVITE\r\n" \
          "Record-Route: <sip:proxy.example.com;lr>\r\n" \
          "Contact: <sip:alice@192.0.2.10>\r\n" \
          "Privacy: header\r\n" \
          "Content-Length: 0\r\n\r\n"
    original = RSIP::Message.parse(raw)

    result = PrivacyService.apply(original, contact_uri: "sip:anon@service.example.com")
    wire = result["message"].serialize

    expect(result["message"]).to be_a(SIPRequest)
    expect(wire).not_to include("Record-Route")
    expect(wire).not_to include("Privacy:")
    expect(wire).to include("Contact: <sip:anon@service.example.com>")
    expect(original.serialize).to include("Record-Route")
  end

  # RFC 3323 Section 5: a critical level the service cannot honour leaves the
  # message untouched so the caller can answer 500.
  it "returns the message unchanged when critical cannot be honoured" do
    message = request_with(
      [
        Header.parse_line("Privacy: session;critical"),
        Header.parse_line("Contact: <sip:alice@192.0.2.10>")
      ]
    )

    result = PrivacyService.apply(message, contact_uri: "sip:anon@service.example.com")

    expect(result["failed"]).to eq(true)
    expect(result["message"].serialize).to eq(message.serialize)
  end
end
