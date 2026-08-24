require "spec_helper"

include RSIP::Message

describe RSIP::Message::ReasonHelper do
  let(:bye_request) do
    Message.parse(
      "BYE sip:callee@example.com SIP/2.0\r\n" \
      "Via: SIP/2.0/UDP uac.example.com;branch=z9hG4bKreasonbye\r\n" \
      "From: \"Caller\" <sip:caller@uac.example.com>;tag=local-tag-123\r\n" \
      "To: <sip:callee@example.com>;tag=remote-tag-456\r\n" \
      "Call-ID: reason-bye-call@uac.example.com\r\n" \
      "CSeq: 2 BYE\r\n" \
      "Max-Forwards: 70\r\n" \
      "Reason: SIP;cause=200;text=\"Call completed elsewhere\", Q.850;cause=16;text=\"Normal call clearing\"\r\n" \
      "Reason: ISUP;cause=31;text=\"Normal, unspecified\"\r\n" \
      "Content-Length: 0\r\n" \
      "\r\n"
    )
  end

  let(:cancel_request) do
    Message.parse(
      "CANCEL sip:callee@example.com SIP/2.0\r\n" \
      "Via: SIP/2.0/UDP uac.example.com;branch=z9hG4bKreasoncancel\r\n" \
      "From: <sip:caller@uac.example.com>;tag=cancel-local-tag\r\n" \
      "To: <sip:callee@example.com>\r\n" \
      "Call-ID: reason-cancel-call@uac.example.com\r\n" \
      "CSeq: 1 CANCEL\r\n" \
      "Reason: isup;cause=41;text=\"Temporary failure\"\r\n" \
      "Reason: sip;cause=487;text=\"Request terminated\"\r\n" \
      "Content-Length: 0\r\n" \
      "\r\n"
    )
  end

  let(:invite_without_reason) do
    Message.parse(
      "INVITE sip:callee@example.com SIP/2.0\r\n" \
      "Via: SIP/2.0/UDP uac.example.com;branch=z9hG4bKnoreason\r\n" \
      "From: <sip:caller@uac.example.com>;tag=no-reason-local\r\n" \
      "To: <sip:callee@example.com>\r\n" \
      "Call-ID: no-reason-call@uac.example.com\r\n" \
      "CSeq: 1 INVITE\r\n" \
      "Content-Length: 0\r\n" \
      "\r\n"
    )
  end

  describe ".reason_causes" do
    it "parses multiple Reason headers and comma-separated values" do
      expect(ReasonHelper.reason_causes(bye_request)).to eq(
        [
          { "protocol" => "SIP", "cause" => 200, "text" => "Call completed elsewhere" },
          { "protocol" => "Q.850", "cause" => 16, "text" => "Normal call clearing" },
          { "protocol" => "ISUP", "cause" => 31, "text" => "Normal, unspecified" }
        ]
      )
    end

    it "returns an empty array when no Reason header is present" do
      expect(ReasonHelper.reason_causes(invite_without_reason)).to eq([])
    end
  end

  describe ".q850_cause" do
    it "returns the first Q.850 cause code" do
      expect(ReasonHelper.q850_cause(bye_request)).to eq(16)
    end

    it "matches ISUP protocol names case-insensitively" do
      expect(ReasonHelper.q850_cause(cancel_request)).to eq(41)
    end
  end

  describe ".sip_cause" do
    it "returns the first SIP cause code" do
      expect(ReasonHelper.sip_cause(bye_request)).to eq(200)
    end

    it "matches SIP protocol names case-insensitively" do
      expect(ReasonHelper.sip_cause(cancel_request)).to eq(487)
    end
  end

  describe ".reason_text" do
    it "returns the text from the first Reason value" do
      expect(ReasonHelper.reason_text(bye_request)).to eq("Call completed elsewhere")
    end

    it "returns nil when no Reason header is present" do
      expect(ReasonHelper.reason_text(invite_without_reason)).to be_nil
    end
  end

  describe ".add_reason" do
    it "builds and appends a Reason header with cause and text" do
      headers = []

      header = ReasonHelper.add_reason(
        headers,
        protocol: "Q.850",
        cause: 16,
        text: "Normal call clearing"
      )

      expect(header).to eq(headers.first)
      expect(header.key).to eq("Reason")
      expect(header.value).to eq("Q.850;cause=16;text=\"Normal call clearing\"")
    end

    it "omits optional parameters when they are not provided" do
      headers = []

      header = ReasonHelper.add_reason(headers, protocol: "SIP")

      expect(header.value).to eq("SIP")
    end
  end
end
