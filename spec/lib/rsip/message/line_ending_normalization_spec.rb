require "spec_helper"

include RSIP::Message

# ============================================================================
# Line-ending normalization: parse/lazy_parse/deep_parse accept bare LF input
# RFC 3261 s.7.1 requires CRLF, but real-world devices and log pipelines
# frequently strip CR. The parser normalizes bare LF to CRLF before parsing.
# ============================================================================

describe RSIP::Message, "line-ending normalization" do
  # -- Helpers ---------------------------------------------------------------

  # Build a minimal INVITE with the given line separator and body separator.
  def build_invite(line_sep: "\r\n", body_sep: nil)
    body_sep ||= line_sep * 2
    lines = [
      "INVITE sip:bob@biloxi.com SIP/2.0",
      "Via: SIP/2.0/UDP pc33.atlanta.com;branch=z9hG4bK776asdhds",
      "To: Bob <sip:bob@biloxi.com>",
      "From: Alice <sip:alice@atlanta.com>;tag=1928301774",
      "Call-ID: a84b4c76e66710@pc33.atlanta.com",
      "CSeq: 314159 INVITE",
      "Content-Type: application/sdp",
      "Content-Length: 11",
    ]
    body = "v=0#{line_sep}o=test"
    lines.join(line_sep) + body_sep + body
  end

  def build_response(line_sep: "\r\n", body_sep: nil)
    body_sep ||= line_sep * 2
    lines = [
      "SIP/2.0 200 OK",
      "Via: SIP/2.0/UDP pc33.atlanta.com;branch=z9hG4bK776asdhds",
      "To: Bob <sip:bob@biloxi.com>;tag=a48s",
      "From: Alice <sip:alice@atlanta.com>;tag=1928301774",
      "Call-ID: a84b4c76e66710@pc33.atlanta.com",
      "CSeq: 314159 INVITE",
      "Content-Length: 0",
    ]
    lines.join(line_sep) + body_sep
  end

  # -- Fixtures using the blueprints ----------------------------------------

  let(:invite_lf) { INVITE.gsub("\r\n", "\n") }
  let(:compact_lf) { INVITE_WITH_COMPACT_HEADERS.gsub("\r\n", "\n") }
  let(:redirect_lf) { REDIRECT.gsub("\r\n", "\n") }

  # -- Basic parsing with bare LF -------------------------------------------

  describe "parse" do
    it "parses a request with bare LF line endings" do
      msg = Message.parse(invite_lf)
      msg.should be_an_instance_of SIPRequest
      msg.method.should == "INVITE"
    end

    it "parses a response with bare LF line endings" do
      msg = Message.parse(redirect_lf)
      msg.should be_an_instance_of SIPResponse
      msg.status_code.should == 300
    end

    it "parses compact headers with bare LF line endings" do
      msg = Message.parse(compact_lf)
      msg.should be_an_instance_of SIPRequest
      msg.method.should == "INVITE"
    end

    it "still parses standard CRLF input correctly" do
      msg = Message.parse(INVITE)
      msg.should be_an_instance_of SIPRequest
      msg.method.should == "INVITE"
      msg.headers.should_not be_empty
    end
  end

  # -- All three entry points ------------------------------------------------

  describe "lazy_parse" do
    it "accepts bare LF and returns a valid request" do
      msg = Message.lazy_parse(invite_lf)
      msg.should be_an_instance_of SIPRequest
      msg.headers.should_not be_empty
    end
  end

  describe "deep_parse" do
    it "accepts bare LF and returns a fully parsed request" do
      msg = Message.deep_parse(invite_lf)
      msg.should be_an_instance_of SIPRequest
      msg.fully_parsed?.should == true
    end

    it "accepts bare LF and returns a fully parsed response" do
      msg = Message.deep_parse(redirect_lf)
      msg.should be_an_instance_of SIPResponse
      msg.fully_parsed?.should == true
    end
  end

  # -- Header extraction works -----------------------------------------------

  describe "header extraction" do
    it "extracts all headers from a bare-LF request" do
      msg = Message.parse(invite_lf)
      msg.headers_by_key("via").should_not be_empty
      msg.headers_by_key("to").should_not be_empty
      msg.headers_by_key("from").should_not be_empty
      msg.headers_by_key("call-id").should_not be_empty
      msg.headers_by_key("cseq").should_not be_empty
    end

    it "extracts compact headers from bare-LF input" do
      msg = Message.parse(compact_lf)
      msg.headers_by_key("via").should_not be_empty
      msg.headers_by_key("to").should_not be_empty
      msg.headers_by_key("from").should_not be_empty
      msg.headers_by_key("call-id").should_not be_empty
    end

    it "extracts the same number of headers from LF and CRLF input" do
      crlf_msg = Message.parse(INVITE)
      lf_msg = Message.parse(invite_lf)
      lf_msg.headers.length.should == crlf_msg.headers.length
    end

    it "extracts the same header values from LF and CRLF input" do
      crlf_msg = Message.parse(INVITE)
      lf_msg = Message.parse(invite_lf)

      crlf_msg.headers.each_with_index do |h, idx|
        lf_msg.headers[idx].value.should == h.value
      end
    end
  end

  # -- Telecom helpers work --------------------------------------------------

  describe "telecom helpers with bare LF" do
    it "extracts request_uri from bare-LF request" do
      msg = Message.parse(invite_lf)
      msg.request_uri.should be_an_instance_of SIPURI
      msg.request_uri.host.should == "cp108.routengn.net"
    end

    it "extracts rn from bare-LF request" do
      msg = Message.parse(invite_lf)
      msg.rn.should == "2123334545"
    end

    it "extracts call_id from bare-LF request" do
      msg = Message.parse(invite_lf)
      msg.call_id.should == "8052373-3546475198-453386@ny75_msc1.example.net"
    end

    it "extracts ani from bare-LF request" do
      msg = Message.parse(invite_lf)
      msg.ani.should == "4783979336"
    end
  end

  # -- Body extraction works -------------------------------------------------

  describe "body extraction with bare LF" do
    it "extracts the SDP body from a bare-LF request" do
      msg = Message.parse(invite_lf)
      msg.body.should_not be_nil
      msg.body.should_not be_empty
      msg.body.should include("v=0")
    end

    it "extracts the same body from LF and CRLF input" do
      crlf_msg = Message.parse(INVITE)
      lf_msg = Message.parse(invite_lf)
      lf_msg.body.should == crlf_msg.body
    end

    it "keeps the body bytes that follow a bare-LF blank line" do
      body = ([0x00, 0xFF, 0x0D, 0x0A, 0x0D, 0x0A] + "body\nbytes".bytes).pack("C*")
      raw = "MESSAGE sip:user@example.com SIP/2.0\nContent-Length: #{body.bytesize}\n\n".b + body
      msg = Message.parse(raw, :strict => true)

      msg.body.b.should == body
      msg.serialize.b.should == "MESSAGE sip:user@example.com SIP/2.0\r\nContent-Length: #{body.bytesize}\r\n\r\n".b + body
    end
  end

  # -- Minimal synthetic messages --------------------------------------------

  describe "synthetic messages" do
    it "parses a minimal bare-LF INVITE" do
      raw = build_invite(line_sep: "\n")
      msg = Message.parse(raw)
      msg.should be_an_instance_of SIPRequest
      msg.method.should == "INVITE"
      msg.headers_by_key("via").should_not be_empty
      msg.headers_by_key("call-id").should_not be_empty
    end

    it "parses a minimal bare-LF 200 OK response" do
      raw = build_response(line_sep: "\n")
      msg = Message.parse(raw)
      msg.should be_an_instance_of SIPResponse
      msg.status_code.should == 200
      msg.reason.should == "OK"
    end

    it "parses a minimal CRLF INVITE unchanged" do
      raw = build_invite(line_sep: "\r\n")
      msg = Message.parse(raw)
      msg.should be_an_instance_of SIPRequest
      msg.headers.length.should == 7
    end
  end

  # -- The real-world Ribbon INVITE from the console -------------------------

  describe "real-world Ribbon C15 INVITE with bare LF" do
    let(:ribbon_invite_lf) do
      lines = [
        "INVITE sip:+17155777292;tgrp=SWE_01_LD_TG;trunk-context=10.13.0.9@10.13.0.9:5060;user=phone SIP/2.0",
        "From: \"Spectrum Insura\"<sip:7158589865@10.13.4.100>;tag=f8a6f298-a0d0464-13c4-6006-2ff975a-34324bf3-2ff975a",
        "To: <sip:+17155777292@10.13.0.9:5060>",
        "Call-ID: 7ee1e9-30959-126-993578ef-57833-39221@10.13.4.100",
        "CSeq: 5101 INVITE",
        "Via: SIP/2.0/UDP 10.13.4.100:5060;branch=z9hG4bK-2ff975a-b6673948-3f46c700-f8c8bb08",
        "Allow: INVITE, ACK, OPTIONS, CANCEL, BYE, REFER, PRACK, UPDATE",
        "User-Agent: RIBBON-C15-v20.00_REL01",
        "P-Asserted-Identity: \"Spectrum Insura\"<sip:7158589865@10.13.4.100;user=phone>",
        "Privacy: none",
        "Remote-Party-ID: \"Spectrum Insura\"<sip:7158589865@10.13.4.100;user=phone>;party=calling;privacy=off",
        "History-Info: <sip:17155777292@10.13.0.9>;index=1",
        "Accept: application/sdp",
        "P-Attestation-Indicator: C",
        "P-Origination-Id: 1b271ca8-9c4b-4b64-9f4c-60d2d8270db6",
        "Max-Forwards: 70",
        "Supported: 100rel,replaces,timer",
        "Contact: <sip:7158589865;tgrp=SWE_01_LD_TG;trunk-context=10.13.0.9@10.13.4.100>",
        "Session-Expires: 1800",
        "Min-SE: 90",
        "Content-Type: application/sdp",
        "Content-Length: 233",
        "",
        "v=0",
        "o=- 992669 2570418417 IN IP4 10.13.4.22",
        "s=-",
        "c=IN IP4 10.13.4.22",
        "t=0 0",
        "m=audio 29420 RTP/AVP 0 101",
        "a=rtpmap:0 PCMU/8000",
        "a=rtpmap:101 telephone-event/8000",
        "a=fmtp:101 0-15",
        "a=sendrecv",
        "a=ptime:20",
        "a=silenceSupp:off - - - -",
      ]
      lines.join("\n") + "\n"
    end

    it "parses successfully" do
      msg = Message.parse(ribbon_invite_lf)
      msg.should be_an_instance_of SIPRequest
    end

    it "extracts all 21 headers" do
      msg = Message.parse(ribbon_invite_lf)
      msg.headers.length.should == 21
    end

    it "extracts the method" do
      msg = Message.parse(ribbon_invite_lf)
      msg.method.should == "INVITE"
    end

    it "extracts the request URI" do
      msg = Message.parse(ribbon_invite_lf)
      msg.request_uri.host.should == "10.13.0.9"
    end

    it "extracts call-id" do
      msg = Message.parse(ribbon_invite_lf)
      msg.call_id.should == "7ee1e9-30959-126-993578ef-57833-39221@10.13.4.100"
    end

    it "extracts the body" do
      msg = Message.parse(ribbon_invite_lf)
      msg.body.should include("v=0")
      msg.body.should include("PCMU/8000")
    end

    it "works with deep_parse" do
      msg = Message.deep_parse(ribbon_invite_lf)
      msg.fully_parsed?.should == true
      msg.call_id.should == "7ee1e9-30959-126-993578ef-57833-39221@10.13.4.100"
    end
  end

  # -- Multi-hop Via with bare LF --------------------------------------------

  describe "multi-hop Via with bare LF" do
    it "expands comma-separated Via into individual headers" do
      raw = INVITE.gsub("\r\n", "\n")
      msg = Message.parse(raw)
      msg.headers_by_key("via").length.should == 2
    end
  end

  # -- Repeated headers with bare LF ----------------------------------------

  describe "repeated headers with bare LF" do
    it "preserves multiple Contact headers" do
      msg = Message.parse(invite_lf)
      msg.headers_by_key("contact").length.should == 2
    end

    it "preserves multiple Allow-Events headers" do
      msg = Message.parse(invite_lf)
      msg.headers_by_key("allow-events").length.should == 3
    end
  end
end
