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
