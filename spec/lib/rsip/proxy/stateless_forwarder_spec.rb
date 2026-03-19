# frozen_string_literal: true

require "spec_helper"

RSpec.describe RSIP::Proxy::StatelessForwarder do
  # -------------------------------------------------------------------------
  # Fixtures
  # -------------------------------------------------------------------------

  # Parsed INVITE from blueprints — Max-Forwards: 67, one Via header, has body.
  let(:invite_request) { Message.parse(INVITE) }

  let(:next_hop)   { "sip:nexthop.example.com:5060" }
  let(:proxy_host) { "proxy.example.com:5060" }

  # Forwarded version of the INVITE for shared examples.
  let(:forwarded) do
    described_class.forward(
      invite_request,
      next_hop_uri: next_hop,
      sent_by:      proxy_host,
      transport:    "UDP",
      branch:       "z9hG4bKtestbranch"
    )
  end

  # ---------------------------------------------------------------------------
  # Helper: build a minimal OPTIONS request with the given Max-Forwards value,
  # optionally omitting the header entirely.
  # ---------------------------------------------------------------------------
  def options_request(max_forwards: 70, omit_mf: false)
    lines = [
      "OPTIONS sip:bob@example.com SIP/2.0",
      "Via: SIP/2.0/UDP ua.example.com:5060;branch=z9hG4bKoptions",
      "From: <sip:alice@example.com>;tag=abc",
      "To: <sip:bob@example.com>",
      "Call-ID: options-test@example.com",
      "CSeq: 1 OPTIONS"
    ]
    lines << "Max-Forwards: #{max_forwards}" unless omit_mf
    lines << ""
    lines << ""
    Message.parse(lines.join("\r\n"))
  end

  # ---------------------------------------------------------------------------
  # forward — immutability
  # ---------------------------------------------------------------------------

  describe "#forward" do
    it "returns a new request object (original not mutated)" do
      expect(forwarded).not_to equal(invite_request)
    end

    it "does not alter the original request's headers" do
      original_header_count = invite_request.headers.length
      forwarded # trigger evaluation
      expect(invite_request.headers.length).to eq(original_header_count)
    end

    # -------------------------------------------------------------------------
    # Via header
    # -------------------------------------------------------------------------

    it "adds exactly one Via header to the forwarded request" do
      original_via_count = invite_request.headers_by_key("via").length
      expect(forwarded.headers_by_key("via").length).to eq(original_via_count + 1)
    end

    it "places the proxy Via at the top of the Via list" do
      top_via_value = forwarded.headers_by_key("via").first.value
      expect(top_via_value).to include(proxy_host)
    end

    it "includes the branch in the top Via" do
      top_via_value = forwarded.headers_by_key("via").first.value
      expect(top_via_value).to include("z9hG4bKtestbranch")
    end

    # -------------------------------------------------------------------------
    # Max-Forwards
    # -------------------------------------------------------------------------

    it "decrements Max-Forwards by exactly 1" do
      original_mf = invite_request.headers_by_key("max-forwards").first.parsed_value.object.to_i
      forwarded_mf = forwarded.headers_by_key("max-forwards").first.parsed_value.object.to_i
      expect(forwarded_mf).to eq(original_mf - 1)
    end

    it "keeps exactly one Max-Forwards header in the forwarded request" do
      expect(forwarded.headers_by_key("max-forwards").length).to eq(1)
    end

    # -------------------------------------------------------------------------
    # Request-URI
    # -------------------------------------------------------------------------

    it "sets the Request-URI to next_hop_uri" do
      expect(forwarded.request_uri.full).to eq(next_hop)
    end

    it "does not modify the original request's Request-URI" do
      original_uri = invite_request.request_uri.full
      forwarded # trigger evaluation
      expect(invite_request.request_uri.full).to eq(original_uri)
    end

    # -------------------------------------------------------------------------
    # Error cases
    # -------------------------------------------------------------------------

    it "raises RSIP::SIPError when Max-Forwards is 0" do
      req = options_request(max_forwards: 0)
      expect {
        described_class.forward(req, next_hop_uri: next_hop, sent_by: proxy_host)
      }.to raise_error(RSIP::SIPError, /0/i)
    end

    it "raises RSIP::SIPError when Max-Forwards header is missing" do
      req = options_request(omit_mf: true)
      expect {
        described_class.forward(req, next_hop_uri: next_hop, sent_by: proxy_host)
      }.to raise_error(RSIP::SIPError, /missing/i)
    end

    # -------------------------------------------------------------------------
    # Body / Content-Length
    # -------------------------------------------------------------------------

    it "preserves the body in the forwarded request" do
      expect(forwarded.body).to eq(invite_request.body)
    end

    it "has a correct Content-Length reflecting the actual body bytesize" do
      body_bytes = forwarded.body.to_s.bytesize
      cl_value   = forwarded.headers_by_key("content-length").first.parsed_value.object.to_i
      expect(cl_value).to eq(body_bytes)
    end
  end

  # ---------------------------------------------------------------------------
  # add_record_route
  # ---------------------------------------------------------------------------

  describe "#add_record_route" do
    let(:proxy_uri) { "sip:proxy.example.com;lr" }

    let(:with_rr) do
      described_class.add_record_route(invite_request, proxy_uri: proxy_uri)
    end

    it "returns a new request object (original not mutated)" do
      expect(with_rr).not_to equal(invite_request)
    end

    it "does not add a Record-Route header to the original request" do
      original_rr_count = invite_request.headers_by_key("record-route").length
      with_rr # trigger evaluation
      expect(invite_request.headers_by_key("record-route").length).to eq(original_rr_count)
    end

    it "adds exactly one Record-Route header" do
      original_rr_count = invite_request.headers_by_key("record-route").length
      expect(with_rr.headers_by_key("record-route").length).to eq(original_rr_count + 1)
    end

    it "places the Record-Route as the first header of that type" do
      top_rr = with_rr.headers_by_key("record-route").first.value
      expect(top_rr).to include(proxy_uri)
    end

    it "includes the proxy_uri in the Record-Route value" do
      top_rr = with_rr.headers_by_key("record-route").first.value
      expect(top_rr).to include(proxy_uri)
    end

    # -------------------------------------------------------------------------
    # Combined forward + add_record_route
    # -------------------------------------------------------------------------

    it "produces a request with both Via and Record-Route modifications when chained" do
      result = described_class.add_record_route(forwarded, proxy_uri: proxy_uri)

      original_via_count = invite_request.headers_by_key("via").length
      expect(result.headers_by_key("via").length).to eq(original_via_count + 1)

      top_rr = result.headers_by_key("record-route").first.value
      expect(top_rr).to include(proxy_uri)

      forwarded_mf = result.headers_by_key("max-forwards").first.parsed_value.object.to_i
      original_mf  = invite_request.headers_by_key("max-forwards").first.parsed_value.object.to_i
      expect(forwarded_mf).to eq(original_mf - 1)
    end
  end
end
