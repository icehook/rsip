require "spec_helper"

include RSIP::Message

describe RSIP::Message::ByeHelper do
  let(:invite_request) do
    Message.parse(
      "INVITE sip:callee@example.com SIP/2.0\r\n" \
      "Call-ID: bye-test-call@uac.example.com\r\n" \
      "From: \"Caller\" <sip:caller@uac.example.com>;tag=local-tag-abc\r\n" \
      "To: <sip:callee@example.com>\r\n" \
      "CSeq: 1 INVITE\r\n" \
      "Contact: <sip:caller@192.168.1.1:5060>\r\n" \
      "Via: SIP/2.0/UDP 192.168.1.1:5060;branch=z9hG4bKtest\r\n" \
      "Content-Length: 0\r\n" \
      "\r\n"
    )
  end

  let(:ok_response) do
    Message.parse(
      "SIP/2.0 200 OK\r\n" \
      "Call-ID: bye-test-call@uac.example.com\r\n" \
      "From: \"Caller\" <sip:caller@uac.example.com>;tag=local-tag-abc\r\n" \
      "To: <sip:callee@example.com>;tag=remote-tag-xyz\r\n" \
      "CSeq: 1 INVITE\r\n" \
      "Contact: <sip:callee@192.168.1.2:5060>\r\n" \
      "Via: SIP/2.0/UDP 192.168.1.1:5060;branch=z9hG4bKtest\r\n" \
      "Content-Length: 0\r\n" \
      "\r\n"
    )
  end

  let(:dialog) { RSIP::Dialog.from_uac(invite_request, ok_response) }
  let(:bye)    { ByeHelper.build_bye(dialog) }

  describe ".build_bye" do
    it "returns a SIPRequest" do
      bye.should be_an_instance_of(SIPRequest)
    end

    it "has method BYE" do
      bye.method.should == "BYE"
    end

    it "uses the dialog remote_target as the Request-URI" do
      bye.request_uri.full.should == dialog.remote_target.full
    end

    it "sets Call-ID to the dialog call_id" do
      bye.call_id.should == dialog.call_id
    end

    it "sets CSeq method to BYE" do
      cseq = bye.headers_by_key("cseq").first
      cseq.value.should include("BYE")
    end

    it "increments the dialog local_cseq by one in CSeq" do
      cseq = bye.headers_by_key("cseq").first
      cseq_seq = cseq.parsed_value.object["seq"]
      cseq_seq.should == dialog.local_cseq + 1
    end

    it "sets From to the local URI with local tag" do
      from = bye.headers_by_key("from").first
      from.value.should include(dialog.local_uri.full)
      from.value.should include(dialog.local_tag)
    end

    it "sets To to the remote URI with remote tag" do
      to = bye.headers_by_key("to").first
      to.value.should include(dialog.remote_uri.full)
      to.value.should include(dialog.remote_tag)
    end

    it "sets Max-Forwards to 70" do
      mf = bye.headers_by_key("max-forwards").first
      mf.value.strip.should == "70"
    end

    context "with an empty route set" do
      it "includes no Route headers" do
        bye.headers_by_key("route").should be_empty
      end
    end

    context "with a dialog that has Record-Route headers" do
      let(:invite_with_rr) do
        Message.parse(
          "INVITE sip:callee@example.com SIP/2.0\r\n" \
          "Record-Route: <sip:proxy1.example.com;lr>\r\n" \
          "Record-Route: <sip:proxy2.example.com;lr>\r\n" \
          "Call-ID: bye-rr-call@uac.example.com\r\n" \
          "From: <sip:caller@uac.example.com>;tag=local-rr-tag\r\n" \
          "To: <sip:callee@example.com>\r\n" \
          "CSeq: 3 INVITE\r\n" \
          "Contact: <sip:caller@192.168.1.1:5060>\r\n" \
          "Via: SIP/2.0/UDP 192.168.1.1:5060;branch=z9hG4bKrr\r\n" \
          "Content-Length: 0\r\n" \
          "\r\n"
        )
      end

      let(:ok_with_rr) do
        Message.parse(
          "SIP/2.0 200 OK\r\n" \
          "Record-Route: <sip:proxy1.example.com;lr>\r\n" \
          "Record-Route: <sip:proxy2.example.com;lr>\r\n" \
          "Call-ID: bye-rr-call@uac.example.com\r\n" \
          "From: <sip:caller@uac.example.com>;tag=local-rr-tag\r\n" \
          "To: <sip:callee@example.com>;tag=remote-rr-tag\r\n" \
          "CSeq: 3 INVITE\r\n" \
          "Contact: <sip:callee@192.168.1.2:5060>\r\n" \
          "Via: SIP/2.0/UDP 192.168.1.1:5060;branch=z9hG4bKrr\r\n" \
          "Content-Length: 0\r\n" \
          "\r\n"
        )
      end

      let(:rr_dialog) { RSIP::Dialog.from_uac(invite_with_rr, ok_with_rr) }
      let(:rr_bye)    { ByeHelper.build_bye(rr_dialog) }

      it "adds Route headers from the dialog route set" do
        route_headers = rr_bye.headers_by_key("route")
        route_headers.length.should == 2
      end

      it "orders Route headers matching the dialog route set" do
        route_headers = rr_bye.headers_by_key("route")
        route_headers.first.value.should include(rr_dialog.route_set.first.full)
        route_headers.last.value.should include(rr_dialog.route_set.last.full)
      end

      it "routes through a strict first hop and appends the remote target to Route" do
        strict_response = Message.parse(ok_with_rr.serialize.sub("proxy2.example.com;lr", "proxy2.example.com"))
        strict_dialog = RSIP::Dialog.from_uac(invite_with_rr, strict_response)
        strict_bye = ByeHelper.build_bye(strict_dialog)

        strict_bye.request_uri.full.should == "sip:proxy2.example.com"
        strict_bye.headers_by_key("route").map(&:value).should == [
          "<sip:proxy1.example.com;lr>", "<sip:callee@192.168.1.2:5060>"
        ]
      end
    end
  end
end
