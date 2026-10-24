require "spec_helper"

include RSIP::Message

describe "RFC 4475 torture" do
  # RFC 4475 Section 3.1.1.7: Long Values in Header Fields. Robustness case:
  # 50 Via lines exercising repeated-header accumulation (the RFC example
  # longreq uses the same Via-stacking pattern).
  # ---------------------------------------------------------------------------
  # Oversized message with many Via headers
  # ---------------------------------------------------------------------------
  describe "oversized message with many Via headers" do
    it "parses a message with 50 Via headers without crashing" do
      via_lines = (1..50).map do |i|
        "Via: SIP/2.0/UDP 192.168.0.#{i}:5060;branch=z9hG4bKbranch#{i}"
      end.join("\r\n")

      msg = "INVITE sip:user@example.com SIP/2.0\r\n" \
            "#{via_lines}\r\n" \
            "To: <sip:user@example.com>\r\n" \
            "From: <sip:caller@example.com>;tag=abc\r\n" \
            "Call-ID: many-via@example.com\r\n" \
            "CSeq: 1 INVITE\r\n" \
            "Content-Length: 0\r\n" \
            "\r\n"

      parsed = Message.parse(msg)
      parsed.should_not be_nil
      parsed.headers_by_key("via").size.should == 50
      parsed.method.should == "INVITE"
    end
  end

  # RFC 3261 Section 7.3: an absent Content-Length is a framing ambiguity
  # (RFC 4475 Section 3.1.2.2 is the contrast - oversized CL); lenient mode
  # consumes the body as available.
  # ---------------------------------------------------------------------------
  # No Content-Length but body present (lenient mode)
  # ---------------------------------------------------------------------------
  describe "message with no Content-Length but body present" do
    it "parses a message with a body but no Content-Length header in lenient mode" do
      msg = "INVITE sip:user@example.com SIP/2.0\r\n" \
            "To: <sip:user@example.com>\r\n" \
            "From: <sip:caller@example.com>;tag=abc\r\n" \
            "Call-ID: no-cl-body@example.com\r\n" \
            "CSeq: 1 INVITE\r\n" \
            "Via: SIP/2.0/UDP 192.168.0.1:5060;branch=z9hG4bKabc\r\n" \
            "Content-Type: text/plain\r\n" \
            "\r\n" \
            "This is a body without a content-length"

      parsed = Message.parse(msg)
      parsed.should_not be_nil
      parsed.method.should == "INVITE"
    end
  end

  # RFC 4475 Section 3.1.2.2: Content Length Larger Than Message (lenient
  # mode: extract what is available rather than fail framing).
  # ---------------------------------------------------------------------------
  # Content-Length exceeding actual body (lenient mode)
  # ---------------------------------------------------------------------------
  describe "Content-Length exceeding actual body" do
    it "extracts what is available when Content-Length exceeds body size in lenient mode" do
      msg = "INVITE sip:user@example.com SIP/2.0\r\n" \
            "To: <sip:user@example.com>\r\n" \
            "From: <sip:caller@example.com>;tag=abc\r\n" \
            "Call-ID: oversized-cl@example.com\r\n" \
            "CSeq: 1 INVITE\r\n" \
            "Via: SIP/2.0/UDP 192.168.0.1:5060;branch=z9hG4bKabc\r\n" \
            "Content-Length: 9999\r\n" \
            "\r\n" \
            "Small body"

      parsed = Message.parse(msg)
      parsed.should_not be_nil
    end
  end

  # RFC 3261 Section 7.3: a header field MUST have a colon after its name
  # (message-header = field-name ":" [field-value]). Robustness case: line
  # missing the colon is skipped in lenient mode, not an RFC 4475 case.
  # ---------------------------------------------------------------------------
  # Header line with no colon (lenient mode skips it)
  # ---------------------------------------------------------------------------
  describe "header line with no colon" do
    it "skips a header line without a colon in lenient mode" do
      msg = "INVITE sip:user@example.com SIP/2.0\r\n" \
            "To: <sip:user@example.com>\r\n" \
            "From: <sip:caller@example.com>;tag=abc\r\n" \
            "Call-ID: no-colon@example.com\r\n" \
            "CSeq: 1 INVITE\r\n" \
            "Via: SIP/2.0/UDP 192.168.0.1:5060;branch=z9hG4bKabc\r\n" \
            "ThisLineHasNoColon\r\n" \
            "Content-Length: 0\r\n" \
            "\r\n"

      parsed = Message.parse(msg)
      parsed.should_not be_nil
    end
  end

  # RFC 3261 Section 7.3: field-value may be empty ("Header: \r\n").
  # Robustness case; not an RFC 4475 scenario.
  # ---------------------------------------------------------------------------
  # Header with empty value ("Header: \r\n")
  # ---------------------------------------------------------------------------
  describe "header with empty value" do
    it "parses a header with an empty value" do
      msg = "INVITE sip:user@example.com SIP/2.0\r\n" \
            "To: <sip:user@example.com>\r\n" \
            "From: <sip:caller@example.com>;tag=abc\r\n" \
            "Call-ID: empty-header@example.com\r\n" \
            "CSeq: 1 INVITE\r\n" \
            "Via: SIP/2.0/UDP 192.168.0.1:5060;branch=z9hG4bKabc\r\n" \
            "X-Empty:\r\n" \
            "Content-Length: 0\r\n" \
            "\r\n"

      parsed = Message.parse(msg)
      parsed.should_not be_nil

      empty_headers = parsed.headers_by_key("x-empty")
      empty_headers.should_not be_empty
      empty_headers.first.value.strip.should be_empty
    end
  end

  # RFC 3261 Section 7.3.1 / 20.42: repeated header fields combine in order;
  # Via is a multi-value field, so repetition is valid, unlike the duplicate
  # singleton fields of RFC 4475 Section 3.3.8. Robustness case.
  # ---------------------------------------------------------------------------
  # Multiple header lines with the same key
  # ---------------------------------------------------------------------------
  describe "multiple header lines with the same key" do
    it "collects all headers with the same key and returns the first via parse_line" do
      msg = "INVITE sip:user@example.com SIP/2.0\r\n" \
            "To: <sip:user@example.com>\r\n" \
            "From: <sip:caller@example.com>;tag=abc\r\n" \
            "Call-ID: repeated-header@example.com\r\n" \
            "CSeq: 1 INVITE\r\n" \
            "Via: SIP/2.0/UDP 10.0.0.1:5060;branch=z9hG4bK001\r\n" \
            "Via: SIP/2.0/UDP 10.0.0.2:5060;branch=z9hG4bK002\r\n" \
            "Via: SIP/2.0/UDP 10.0.0.3:5060;branch=z9hG4bK003\r\n" \
            "Content-Length: 0\r\n" \
            "\r\n"

      parsed = Message.parse(msg)
      vias = parsed.headers_by_key("via")
      vias.size.should == 3
      vias.first.value.strip.should =~ /10\.0\.0\.1/
    end
  end

  # RFC 4475 Section 3.3.4: unknown URI schemes in To/From/Contact (available
  # schemes in header fields, syntactically valid). Contact is RFC 3261
  # Section 20.10; pres:/im: URIs are outside the RFC 3261 grammar but a
  # parser must not fail on them. Robustness case.
  # ---------------------------------------------------------------------------
  # Unusual but valid URI schemes in headers
  # ---------------------------------------------------------------------------
  describe "unusual URI schemes in headers" do
    it "parses Contact headers with pres: and im: URI schemes" do
      msg = "INVITE sip:user@example.com SIP/2.0\r\n" \
            "To: <sip:user@example.com>\r\n" \
            "From: <sip:caller@example.com>;tag=abc\r\n" \
            "Call-ID: unusual-uri@example.com\r\n" \
            "CSeq: 1 INVITE\r\n" \
            "Via: SIP/2.0/UDP 192.168.0.1:5060;branch=z9hG4bKabc\r\n" \
            "Contact: <pres:alice@example.com>\r\n" \
            "Contact: <im:bob@example.com>\r\n" \
            "Content-Length: 0\r\n" \
            "\r\n"

      parsed = Message.parse(msg)
      parsed.should_not be_nil

      contacts = parsed.headers_by_key("contact")
      contacts.size.should == 2
    end
  end

  # RFC 4475 Section 3.1.1.7: Long Values in Header Fields (10k+ char value).
  # ---------------------------------------------------------------------------
  # Very long header value (10000+ chars)
  # ---------------------------------------------------------------------------
  describe "very long header value" do
    it "parses a very long header value without OOM or crash" do
      long_value = "X-LongHeader: #{'A' * 10_000}\r\n"

      msg = "INVITE sip:user@example.com SIP/2.0\r\n" \
            "To: <sip:user@example.com>\r\n" \
            "From: <sip:caller@example.com>;tag=abc\r\n" \
            "Call-ID: long-header@example.com\r\n" \
            "CSeq: 1 INVITE\r\n" \
            "Via: SIP/2.0/UDP 192.168.0.1:5060;branch=z9hG4bKabc\r\n" \
            "#{long_value}" \
            "Content-Length: 0\r\n" \
            "\r\n"

      parsed = Message.parse(msg)
      parsed.should_not be_nil
    end
  end

  # RFC 3261 Section 7.2 / 19.1.2: SIP messages are UTF-8; a raw non-UTF-8
  # byte is outside the RFC. Robustness case in lenient mode; no RFC 4475
  # counterpart, and behavior is documented in the AGENTS.md parse contract.
  # ---------------------------------------------------------------------------
  # Non-UTF-8 bytes in URI
  # ---------------------------------------------------------------------------
  describe "non-UTF-8 bytes in URI" do
    it "parses URIs with non-UTF-8 bytes in lenient mode" do
      # Build the message in binary encoding so the invalid UTF-8 byte in the
      # Request-URI does not crash String#split in the framing step.
      msg = "INVITE ".b + "sip:user\xFF@example.com".b + " SIP/2.0\r\n".b + \
            "To: <sip:user@example.com>\r\n".b + \
            "From: <sip:caller@example.com>;tag=abc\r\n".b + \
            "Call-ID: non-utf8@example.com\r\n".b + \
            "CSeq: 1 INVITE\r\n".b + \
            "Via: SIP/2.0/UDP 192.168.0.1:5060;branch=z9hG4bKabc\r\n".b + \
            "Content-Length: 0\r\n".b + \
            "\r\n".b

      parsed = Message.parse(msg)
      parsed.should_not be_nil
    end
  end

  # RFC 3261 Section 7.3.1: header field line folding with HTAB continuation
  # (not in RFC 4475; filed here as a parser robustness case).
  # ---------------------------------------------------------------------------
  # Tab-indented continuation lines (RFC 3261 Section 7.3.1)
  # ---------------------------------------------------------------------------
  describe "tab-indented continuation lines" do
    it "unfolds continuation lines indented with HTAB per RFC 3261 Section 7.3.1" do
      # Build a message with a folded header value using tab for continuation indent
      subject_val = "X-Subject: this is a very long\r\n\tsubject value that spans\r\n\tmultiple lines"
      msg = "INVITE sip:user@example.com SIP/2.0\r\n" \
            "To: <sip:user@example.com>\r\n" \
            "From: <sip:caller@example.com>;tag=abc\r\n" \
            "Call-ID: tab-fold@example.com\r\n" \
            "CSeq: 1 INVITE\r\n" \
            "Via: SIP/2.0/UDP 192.168.0.1:5060;branch=z9hG4bKabc\r\n" \
            "#{subject_val}\r\n" \
            "Content-Length: 0\r\n" \
            "\r\n"

      parsed = Message.parse(msg)
      parsed.should_not be_nil

      folded_headers = parsed.headers_by_key("x-subject")
      folded_headers.should_not be_empty
      unfolded_value = folded_headers.first.value
      unfolded_value.should include("multiple lines")
      # The continuation should have been unfolded into the first line
      unfolded_value.should include("subject value")
    end
  end
end
