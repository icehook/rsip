require "spec_helper"

include RSIP::Message

describe RSIP::Message::PrackHelper do
  # Build a minimal reliable provisional response fixture.
  def reliable_180(rseq: 988789, cseq_num: 1, method: "INVITE", routing: [])
    raw = "SIP/2.0 180 Ringing\r\n" \
          "Via: SIP/2.0/UDP 192.0.2.10:5060;branch=z9hG4bK-prack1\r\n" \
          "From: <sip:alice@example.com>;tag=a1\r\n" \
          "To: <sip:bob@example.com>;tag=b1\r\n" \
          "Call-ID: prack-test@example.com\r\n" \
          "CSeq: #{cseq_num} #{method}\r\n" \
          "RSeq: #{rseq}\r\n" \
          "Require: 100rel\r\n" \
          "#{routing.map { |line| "#{line}\r\n" }.join}" \
          "Content-Length: 0\r\n\r\n"
    RSIP::Message.parse(raw)
  end

  def invite_request(cseq_num: 1)
    raw = "INVITE sip:bob@example.com SIP/2.0\r\n" \
          "Via: SIP/2.0/UDP 192.0.2.10:5060;branch=z9hG4bK-invite1\r\n" \
          "From: <sip:alice@example.com>;tag=a1\r\n" \
          "To: <sip:bob@example.com>\r\n" \
          "Call-ID: prack-test@example.com\r\n" \
          "CSeq: #{cseq_num} INVITE\r\n" \
          "Max-Forwards: 70\r\n" \
          "Content-Length: 0\r\n\r\n"
    RSIP::Message.parse(raw)
  end

  describe ".reliable_provisional?" do
    it "returns true for a 180 with RSeq and Require: 100rel" do
      PrackHelper.reliable_provisional?(reliable_180).should == true
    end

    it "returns false for a 200 OK" do
      raw = "SIP/2.0 200 OK\r\n" \
            "From: <sip:alice@example.com>;tag=a1\r\n" \
            "To: <sip:bob@example.com>;tag=b1\r\n" \
            "Call-ID: x@example.com\r\n" \
            "CSeq: 1 INVITE\r\n" \
            "Content-Length: 0\r\n\r\n"
      ok = RSIP::Message.parse(raw)
      PrackHelper.reliable_provisional?(ok).should == false
    end

    it "returns false for a 180 without RSeq header" do
      raw = "SIP/2.0 180 Ringing\r\n" \
            "From: <sip:alice@example.com>;tag=a1\r\n" \
            "To: <sip:bob@example.com>;tag=b1\r\n" \
            "Call-ID: x@example.com\r\n" \
            "CSeq: 1 INVITE\r\n" \
            "Require: 100rel\r\n" \
            "Content-Length: 0\r\n\r\n"
      resp = RSIP::Message.parse(raw)
      PrackHelper.reliable_provisional?(resp).should == false
    end

    it "returns false for a 180 without Require: 100rel" do
      raw = "SIP/2.0 180 Ringing\r\n" \
            "From: <sip:alice@example.com>;tag=a1\r\n" \
            "To: <sip:bob@example.com>;tag=b1\r\n" \
            "Call-ID: x@example.com\r\n" \
            "CSeq: 1 INVITE\r\n" \
            "RSeq: 1\r\n" \
            "Content-Length: 0\r\n\r\n"
      resp = RSIP::Message.parse(raw)
      PrackHelper.reliable_provisional?(resp).should == false
    end

    it "returns false for a 100 Trying (not a reliable provisional)" do
      raw = "SIP/2.0 100 Trying\r\n" \
            "From: <sip:alice@example.com>;tag=a1\r\n" \
            "To: <sip:bob@example.com>\r\n" \
            "Call-ID: x@example.com\r\n" \
            "CSeq: 1 INVITE\r\n" \
            "RSeq: 1\r\n" \
            "Require: 100rel\r\n" \
            "Content-Length: 0\r\n\r\n"
      resp = RSIP::Message.parse(raw)
      PrackHelper.reliable_provisional?(resp).should == false
    end
  end

  describe ".build_prack" do
    let(:provisional) { reliable_180 }
    let(:orig_invite) { invite_request }

    let(:prack) do
      PrackHelper.build_prack(
        provisional,
        orig_invite,
        :cseq => 2,
        :via => "SIP/2.0/UDP 192.0.2.10:5060;branch=z9hG4bK-prk1"
      )
    end

    it "returns a SIPRequest" do
      prack.should be_an_instance_of(SIPRequest)
    end

    it "uses PRACK as the method" do
      prack.method.should == "PRACK"
    end

    it "includes an RAck header with rseq cseq method" do
      rack = prack.headers_by_key("rack").first
      rack.should_not be_nil
      rack.value.should == "988789 1 INVITE"
    end

    it "RAck parsed_value rseq matches provisional RSeq" do
      rack = prack.headers_by_key("rack").first
      rack.parsed_value.object["rseq"].should == 988789
    end

    it "RAck parsed_value cseq matches original CSeq number" do
      rack = prack.headers_by_key("rack").first
      rack.parsed_value.object["cseq"].should == 1
    end

    it "RAck parsed_value method matches original method" do
      rack = prack.headers_by_key("rack").first
      rack.parsed_value.object["method"].should == "INVITE"
    end

    it "copies From header from original invite" do
      prack.headers_by_key("from").first.value.should include("sip:alice@example.com")
    end

    it "copies To header from provisional response" do
      prack.headers_by_key("to").first.value.should include("sip:bob@example.com")
    end

    it "copies Call-ID from original invite" do
      prack.headers_by_key("call-id").first.value.should == "prack-test@example.com"
    end

    it "sets CSeq with PRACK method token" do
      prack.headers_by_key("cseq").first.value.should == "2 PRACK"
    end

    it "includes Via header when provided" do
      prack.headers_by_key("via").first.value.should include("branch=z9hG4bK-prk1")
    end

    it "sets Content-Length to zero (no body)" do
      prack.headers_by_key("content-length").first.value.to_i.should == 0
    end

    it "sets the Contact target and reverses the provisional Record-Route set" do
      response = reliable_180(routing: [
        "Record-Route: <sip:first.example.com;lr>, <sip:second.example.com;lr>",
        "Record-Route: <sip:third.example.com;lr>",
        "m: <sip:bob@device.example.com;transport=tcp>"
      ])
      routed = PrackHelper.build_prack(response, orig_invite, :cseq => 2)

      routed.request_uri.full.should == "sip:bob@device.example.com;transport=tcp"
      routed.headers_by_key("route").map(&:value).should == [
        "<sip:third.example.com;lr>", "<sip:second.example.com;lr>", "<sip:first.example.com;lr>"
      ]
      routed.headers_by_key("record-route").should be_empty
    end

    it "uses the strict first hop as the Request-URI and appends the fallback target" do
      response = reliable_180(routing: [
        "Record-Route: <sip:loose.example.com;lr>, <sip:strict.example.com>"
      ])
      routed = PrackHelper.build_prack(response, orig_invite, :cseq => 2)

      routed.request_uri.full.should == "sip:strict.example.com"
      routed.headers_by_key("route").map(&:value).should == [
        "<sip:loose.example.com;lr>", "<sip:bob@example.com>"
      ]
    end

    it "raises ArgumentError when provisional has no RSeq header" do
      no_rseq_raw = "SIP/2.0 180 Ringing\r\n" \
                    "From: <sip:alice@example.com>;tag=a1\r\n" \
                    "To: <sip:bob@example.com>;tag=b1\r\n" \
                    "Call-ID: x@example.com\r\n" \
                    "CSeq: 1 INVITE\r\n" \
                    "Require: 100rel\r\n" \
                    "Content-Length: 0\r\n\r\n"
      no_rseq = RSIP::Message.parse(no_rseq_raw)
      expect do
        PrackHelper.build_prack(no_rseq, orig_invite, :cseq => 2)
      end.to raise_error(ArgumentError, /RSeq/)
    end

    it "round-trips through serialization and parse" do
      reparsed = RSIP::Message.parse(prack.to_sip_string)
      reparsed.method.should == "PRACK"
      reparsed.headers_by_key("rack").first.value.should == "988789 1 INVITE"
    end
  end
end
