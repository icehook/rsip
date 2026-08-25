# frozen_string_literal: true

require "spec_helper"

RSpec.describe RSIP::Proxy::ViaHelper do
  # ---------------------------------------------------------------------------
  # Fixtures
  # ---------------------------------------------------------------------------

  # Parsed INVITE from blueprints — has Max-Forwards: 67 and one Via header.
  let(:invite_request) { Message.parse(INVITE) }

  # Parsed 300 Redirect from blueprints — has one Via: 65.200.189.117:5060.
  let(:redirect_response) { Message.parse(REDIRECT) }

  # Response with two distinct Via headers for top-removal ordering tests.
  let(:two_via_response) do
    raw = [
      "SIP/2.0 200 OK",
      "Via: SIP/2.0/UDP proxy.example.com:5060;branch=z9hG4bKproxy1",
      "Via: SIP/2.0/UDP ua.example.com:5060;branch=z9hG4bKua1",
      "From: <sip:alice@example.com>;tag=1234",
      "To: <sip:bob@example.com>;tag=5678",
      "Call-ID: two-via-test@example.com",
      "CSeq: 1 INVITE",
      "Content-Length: 0",
      "",
      ""
    ].join("\r\n")
    Message.parse(raw)
  end

  # Request with Max-Forwards: 5 for decrement validation.
  let(:request_mf5) do
    raw = [
      "OPTIONS sip:bob@example.com SIP/2.0",
      "Via: SIP/2.0/UDP ua.example.com:5060;branch=z9hG4bKtest",
      "From: <sip:alice@example.com>;tag=abc",
      "To: <sip:bob@example.com>",
      "Max-Forwards: 5",
      "Call-ID: mf5-test@example.com",
      "CSeq: 1 OPTIONS",
      "",
      ""
    ].join("\r\n")
    Message.parse(raw)
  end

  # Request with Max-Forwards: 0 — forwarding must be refused.
  let(:request_mf0) do
    raw = [
      "OPTIONS sip:bob@example.com SIP/2.0",
      "Via: SIP/2.0/UDP ua.example.com:5060;branch=z9hG4bKtest",
      "From: <sip:alice@example.com>;tag=abc",
      "To: <sip:bob@example.com>",
      "Max-Forwards: 0",
      "Call-ID: mf0-test@example.com",
      "CSeq: 1 OPTIONS",
      "",
      ""
    ].join("\r\n")
    Message.parse(raw)
  end

  # Request with no Max-Forwards header at all.
  let(:request_no_mf) do
    raw = [
      "OPTIONS sip:bob@example.com SIP/2.0",
      "Via: SIP/2.0/UDP ua.example.com:5060;branch=z9hG4bKtest",
      "From: <sip:alice@example.com>;tag=abc",
      "To: <sip:bob@example.com>",
      "Call-ID: no-mf-test@example.com",
      "CSeq: 1 OPTIONS",
      "",
      ""
    ].join("\r\n")
    Message.parse(raw)
  end

  # Response with no Via headers at all.
  let(:response_no_via) do
    raw = [
      "SIP/2.0 200 OK",
      "From: <sip:alice@example.com>;tag=1234",
      "To: <sip:bob@example.com>;tag=5678",
      "Call-ID: no-via-test@example.com",
      "CSeq: 1 INVITE",
      "Content-Length: 0",
      "",
      ""
    ].join("\r\n")
    Message.parse(raw)
  end

  # ---------------------------------------------------------------------------
  # add_via
  # ---------------------------------------------------------------------------

  describe ".add_via" do
    subject(:new_request) do
      RSIP::Proxy::ViaHelper.add_via(
        invite_request,
        sent_by: "proxy.example.com:5060",
        transport: "UDP"
      )
    end

    # 1. Returns a new object — original is never mutated.
    it "returns a new request object without mutating the original" do
      original_via_count = invite_request.headers_by_key("via").size
      expect(new_request).not_to equal(invite_request)
      expect(invite_request.headers_by_key("via").size).to eq(original_via_count)
    end

    # 2. Exactly one more Via header than the original.
    it "adds exactly one more Via header than the original request" do
      original_count = invite_request.headers_by_key("via").size
      expect(new_request.headers_by_key("via").size).to eq(original_count + 1)
    end

    # 3. Top Via contains the sent_by value.
    it "prepends a Via whose value contains the sent_by host:port" do
      top_via = new_request.headers_by_key("via").first
      expect(top_via.value).to include("proxy.example.com:5060")
    end

    # 4. Transport appears in the new top Via.
    it "embeds the specified transport in the new top Via" do
      top_via = new_request.headers_by_key("via").first
      expect(top_via.value).to match(%r{SIP/2\.0/UDP})
    end

    # 5. Auto-generated branch starts with the RFC 3261 magic cookie.
    it "auto-generates a branch starting with the RFC 3261 magic cookie 'z9hG4bK'" do
      top_via = new_request.headers_by_key("via").first
      expect(top_via.value).to match(/;branch=z9hG4bK[0-9a-f]{16}/)
    end

    # 6. A caller-supplied branch value is used verbatim.
    it "uses the caller-supplied branch value when provided" do
      req = RSIP::Proxy::ViaHelper.add_via(
        invite_request,
        sent_by: "proxy.example.com:5060",
        branch: "z9hG4bKcustom99"
      )
      top_via = req.headers_by_key("via").first
      expect(top_via.value).to include("branch=z9hG4bKcustom99")
    end
  end

  # ---------------------------------------------------------------------------
  # remove_top_via
  # ---------------------------------------------------------------------------

  describe ".remove_top_via" do
    # 7. One fewer Via header than the original.
    it "returns a new response with one fewer Via header" do
      original_count = two_via_response.headers_by_key("via").size
      new_response = RSIP::Proxy::ViaHelper.remove_top_via(two_via_response)
      expect(new_response.headers_by_key("via").size).to eq(original_count - 1)
    end

    # 8. The *top* Via is the one removed, not some other.
    it "removes the top Via, leaving the second Via as the new top" do
      new_response = RSIP::Proxy::ViaHelper.remove_top_via(two_via_response)
      remaining_top = new_response.headers_by_key("via").first
      expect(remaining_top.value).to include("ua.example.com:5060")
    end
  end

  # ---------------------------------------------------------------------------
  # validate_top_via
  # ---------------------------------------------------------------------------

  describe ".validate_top_via" do
    # 9. Returns true when sent-by matches the top Via (case-insensitive host).
    it "returns true when the top Via sent-by matches the expected value" do
      expect(
        RSIP::Proxy::ViaHelper.validate_top_via(redirect_response, "65.200.189.117:5060")
      ).to be(true)
    end

    # 10. Returns false when sent-by does not match.
    it "returns false when the top Via sent-by does not match" do
      expect(
        RSIP::Proxy::ViaHelper.validate_top_via(redirect_response, "10.0.0.1:5060")
      ).to be(false)
    end

    # 11. Returns false when no Via header exists at all.
    it "returns false when the response has no Via header" do
      expect(
        RSIP::Proxy::ViaHelper.validate_top_via(response_no_via, "65.200.189.117:5060")
      ).to be(false)
    end
  end

  # ---------------------------------------------------------------------------
  # decrement_max_forwards
  # ---------------------------------------------------------------------------

  describe ".decrement_max_forwards" do
    # 12. Returns current value minus 1.
    it "returns Max-Forwards value decremented by 1 (5 → 4)" do
      expect(RSIP::Proxy::ViaHelper.decrement_max_forwards(request_mf5)).to eq(4)
    end

    # 13. Raises when Max-Forwards is 0.
    it "raises SIPError when Max-Forwards is already 0" do
      expect {
        RSIP::Proxy::ViaHelper.decrement_max_forwards(request_mf0)
      }.to raise_error(RSIP::SIPError, /Max-Forwards is 0/)
    end

    # 14. Raises when Max-Forwards header is absent.
    it "raises SIPError when the Max-Forwards header is missing" do
      expect {
        RSIP::Proxy::ViaHelper.decrement_max_forwards(request_no_mf)
      }.to raise_error(RSIP::SIPError, /Max-Forwards header missing/)
    end
  end
end

# =============================================================================
# RFC 3581 — rport parameter in add_via and stamp_received_rport
# =============================================================================
RSpec.describe RSIP::Proxy::ViaHelper, "RFC 3581 rport" do
  let(:raw_invite) do
    "INVITE sip:bob@biloxi.com SIP/2.0\r\n" \
    "Via: SIP/2.0/UDP pc33.atlanta.com;branch=z9hG4bK776asdhds\r\n" \
    "Max-Forwards: 70\r\n" \
    "To: Bob <sip:bob@biloxi.com>\r\n" \
    "From: Alice <sip:alice@atlanta.com>;tag=1928301774\r\n" \
    "Call-ID: a84b4c76e66710@pc33.atlanta.com\r\n" \
    "CSeq: 314159 INVITE\r\n" \
    "Content-Length: 0\r\n" \
    "\r\n"
  end

  let(:request) { RSIP::Message.parse(raw_invite) }

  # ---------------------------------------------------------------------------
  # add_via with rport: true
  # ---------------------------------------------------------------------------
  describe ".add_via with rport: true" do
    subject(:new_req) do
      described_class.add_via(request,
                              sent_by: "proxy.example.com:5060",
                              transport: "UDP",
                              branch: "z9hG4bKtest",
                              rport: true)
    end

    it "prepends a Via with the bare rport parameter" do
      top_via_value = new_req.headers_by_key("via").first.value
      expect(top_via_value).to include(";rport")
    end

    it "leaves the original Via intact as second Via" do
      via_headers = new_req.headers_by_key("via")
      expect(via_headers.length).to eq(2)
      expect(via_headers.last.value).to include("pc33.atlanta.com")
    end
  end

  describe ".add_via without rport (default)" do
    subject(:new_req) do
      described_class.add_via(request,
                              sent_by: "proxy.example.com:5060",
                              transport: "UDP",
                              branch: "z9hG4bKtest")
    end

    it "does not include rport in the Via" do
      top_via_value = new_req.headers_by_key("via").first.value
      expect(top_via_value).not_to include("rport")
    end
  end

  # ---------------------------------------------------------------------------
  # stamp_received_rport
  # ---------------------------------------------------------------------------
  describe ".stamp_received_rport" do
    let(:raw_with_rport) do
      "INVITE sip:bob@biloxi.com SIP/2.0\r\n" \
      "Via: SIP/2.0/UDP pc33.atlanta.com;branch=z9hG4bKtest;rport\r\n" \
      "Max-Forwards: 70\r\n" \
      "To: Bob <sip:bob@biloxi.com>\r\n" \
      "From: Alice <sip:alice@atlanta.com>;tag=1928301774\r\n" \
      "Call-ID: test123@atlanta.com\r\n" \
      "CSeq: 1 INVITE\r\n" \
      "Content-Length: 0\r\n" \
      "\r\n"
    end

    let(:req_with_rport) { RSIP::Message.parse(raw_with_rport) }

    it "fills in rport value when bare rport parameter is present (RFC 3581 Section 4)" do
      stamped = described_class.stamp_received_rport(req_with_rport, "10.0.0.1", 61234)
      via_value = stamped.headers_by_key("via").first.value
      expect(via_value).to include("rport=61234")
    end

    it "adds received= when source host differs from sent-by (RFC 3261 Section 18.2.1)" do
      stamped = described_class.stamp_received_rport(req_with_rport, "203.0.113.5", 61234)
      via_value = stamped.headers_by_key("via").first.value
      expect(via_value).to include("received=203.0.113.5")
    end

    it "does not add received= when source host matches sent-by" do
      stamped = described_class.stamp_received_rport(req_with_rport, "pc33.atlanta.com", 5060)
      via_value = stamped.headers_by_key("via").first.value
      expect(via_value).not_to include("received=")
    end

    it "does not stamp rport when no rport parameter is present" do
      stamped = described_class.stamp_received_rport(request, "10.0.0.1", 5060)
      via_value = stamped.headers_by_key("via").first.value
      expect(via_value).not_to include("rport=")
    end

    it "returns the original request unchanged when it has no Via headers" do
      raw_no_via = "OPTIONS sip:bob@biloxi.com SIP/2.0\r\nContent-Length: 0\r\n\r\n"
      req_no_via = RSIP::Message.parse(raw_no_via)
      result = described_class.stamp_received_rport(req_no_via, "1.2.3.4", 5060)
      expect(result).to be(req_no_via)
    end

    it "replaces an existing received= value on re-stamp" do
      raw_with_received = "INVITE sip:bob@biloxi.com SIP/2.0\r\n" \
        "Via: SIP/2.0/UDP pc33.atlanta.com;branch=z9hG4bKtest;rport;received=1.1.1.1\r\n" \
        "Max-Forwards: 70\r\nTo: <sip:bob@biloxi.com>\r\nFrom: <sip:alice@atlanta.com>;tag=1\r\n" \
        "Call-ID: xyz\r\nCSeq: 1 INVITE\r\nContent-Length: 0\r\n\r\n"
      req2 = RSIP::Message.parse(raw_with_received)
      stamped = described_class.stamp_received_rport(req2, "2.2.2.2", 5060)
      via_value = stamped.headers_by_key("via").first.value
      expect(via_value).to include("received=2.2.2.2")
      expect(via_value).not_to include("received=1.1.1.1")
    end
  end

  # ---------------------------------------------------------------------------
  # response_target — RFC 3581 symmetric response routing
  # ---------------------------------------------------------------------------

  describe ".response_target" do
    # Response whose top Via has received=203.0.113.5 and rport=61234.
    let(:response_with_received_rport) do
      raw = [
        "SIP/2.0 200 OK",
        "Via: SIP/2.0/UDP pc33.atlanta.com;branch=z9hG4bKtest;received=203.0.113.5;rport=61234",
        "From: <sip:alice@example.com>;tag=1234",
        "To: <sip:bob@example.com>;tag=5678",
        "Call-ID: resp-target-test@example.com",
        "CSeq: 1 INVITE",
        "Content-Length: 0",
        "",
        ""
      ].join("\r\n")
      Message.parse(raw)
    end

    # Response whose top Via has only received (no rport value).
    let(:response_with_received_only) do
      raw = [
        "SIP/2.0 200 OK",
        "Via: SIP/2.0/UDP pc33.atlanta.com;branch=z9hG4bKtest;received=203.0.113.5",
        "From: <sip:alice@example.com>;tag=1234",
        "To: <sip:bob@example.com>;tag=5678",
        "Call-ID: resp-target-test@example.com",
        "CSeq: 1 INVITE",
        "Content-Length: 0",
        "",
        ""
      ].join("\r\n")
      Message.parse(raw)
    end

    # Response whose top Via has plain host:port (no received, no rport).
    let(:response_plain_via) do
      raw = [
        "SIP/2.0 200 OK",
        "Via: SIP/2.0/UDP 65.200.189.117:5060;branch=z9hG4bKtest",
        "From: <sip:alice@example.com>;tag=1234",
        "To: <sip:bob@example.com>;tag=5678",
        "Call-ID: resp-plain-test@example.com",
        "CSeq: 1 INVITE",
        "Content-Length: 0",
        "",
        ""
      ].join("\r\n")
      Message.parse(raw)
    end

    # Response with no Via headers at all.
    let(:response_no_via) do
      raw = [
        "SIP/2.0 200 OK",
        "From: <sip:alice@example.com>;tag=1234",
        "To: <sip:bob@example.com>;tag=5678",
        "Call-ID: no-via-test@example.com",
        "CSeq: 1 INVITE",
        "Content-Length: 0",
        "",
        ""
      ].join("\r\n")
      Message.parse(raw)
    end

    it "returns host:port from received and rport when both are present (RFC 3581 s.4)" do
      result = described_class.response_target(response_with_received_rport)
      expect(result).to eq({ host: "203.0.113.5", port: 61234 })
    end

    it "uses received for host and falls back to Via port when rport has no value" do
      result = described_class.response_target(response_with_received_only)
      expect(result[:host]).to eq("203.0.113.5")
      expect(result[:port]).to eq(5060)
    end

    it "falls back to Via host:port when neither received nor rport are present" do
      result = described_class.response_target(response_plain_via)
      expect(result).to eq({ host: "65.200.189.117", port: 5060 })
    end

    it "returns nil when there is no Via header" do
      result = described_class.response_target(response_no_via)
      expect(result).to be_nil
    end
  end
end
