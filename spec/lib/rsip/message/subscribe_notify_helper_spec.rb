require "spec_helper"

include RSIP::Message

describe RSIP::Message::SubscribeNotifyHelper do
  def build_invite_request
    headers = []
    headers << Header.parse_line("From: <sip:alice@example.com>;tag=a1")
    headers << Header.parse_line("To: <sip:bob@example.com>;tag=b1")
    headers << Header.parse_line("Call-ID: invite-test@example.com")
    headers << Header.parse_line("CSeq: 1 INVITE")
    headers << Header.parse_line("Content-Length: 0")

    SIPRequest.build("INVITE", "sip:bob@example.com", "2.0", headers, "")
  end

  let(:target_uri) { "sip:bob@example.com" }
  let(:from_header) { "<sip:alice@example.com>;tag=a1" }
  let(:to_header) { "<sip:bob@example.com>;tag=b1" }
  let(:call_id) { "subscription@example.com" }
  let(:subscribe) do
    described_class.build_subscribe(
      target_uri,
      :event => "presence",
      :from => from_header,
      :to => to_header,
      :call_id => call_id,
      :cseq => 4,
      :via => "SIP/2.0/UDP 192.0.2.10:5060;branch=z9hG4bK-sub1"
    )
  end

  describe ".build_subscribe" do
    it "returns a SIPRequest" do
      expect(subscribe).to be_an_instance_of(SIPRequest)
    end

    it "uses SUBSCRIBE as the method" do
      expect(subscribe.method).to eq("SUBSCRIBE")
    end

    it "includes the Event header" do
      expect(subscribe.headers_by_key("event").first.value).to eq("presence")
    end

    it "includes the Expires header" do
      expect(subscribe.headers_by_key("expires").first.value.to_i).to eq(3600)
    end

    it "includes a Contact header derived from the From URI" do
      expect(subscribe.headers_by_key("contact").first.value).to eq("<sip:alice@example.com>")
    end

    it "adds Supported: eventlist when Supported is not supplied" do
      expect(subscribe.headers_by_key("supported").first.value).to eq("eventlist")
    end

    it "does not add a default Supported header when one is already provided" do
      with_supported = described_class.build_subscribe(
        target_uri,
        :event => "presence",
        :from => from_header,
        :to => to_header,
        :call_id => call_id,
        :cseq => 5,
        :additional_headers => [Header.parse_line("Supported: replaces")]
      )

      supported_headers = with_supported.headers_by_key("supported")

      expect(supported_headers.length).to eq(1)
      expect(supported_headers.first.value).to eq("replaces")
    end

    it "sets CSeq with the SUBSCRIBE method token" do
      expect(subscribe.headers_by_key("cseq").first.value).to eq("4 SUBSCRIBE")
    end

    it "sets Content-Length to zero" do
      expect(subscribe.headers_by_key("content-length").first.value.to_i).to eq(0)
    end

    it "serializes with SUBSCRIBE framing and headers" do
      data = subscribe.to_sip_string

      expect(data).to include("SUBSCRIBE sip:bob@example.com SIP/2.0\r\n")
      expect(data).to include("Event: presence\r\n")
      expect(data).to include("Expires: 3600\r\n")
    end
  end

  describe ".build_notify" do
    it "builds a NOTIFY request with Event and Subscription-State headers" do
      notify = described_class.build_notify(
        target_uri,
        :event => "presence",
        :subscription_state => "active;expires=300",
        :from => from_header,
        :to => to_header,
        :call_id => call_id,
        :cseq => 6
      )

      expect(notify.method).to eq("NOTIFY")
      expect(notify.headers_by_key("event").first.value).to eq("presence")
      expect(notify.headers_by_key("subscription-state").first.value).to eq("active;expires=300")
      expect(notify.headers_by_key("content-length").first.value.to_i).to eq(0)
      expect(notify.headers_by_key("content-type")).to eq([])
    end

    it "includes Content-Type and the correct Content-Length when the body is present" do
      notify = described_class.build_notify(
        target_uri,
        :event => "presence",
        :subscription_state => "terminated;reason=timeout",
        :from => from_header,
        :to => to_header,
        :call_id => call_id,
        :cseq => 7,
        :body => "state=offline",
        :content_type => "application/simple-message-summary"
      )

      expect(notify.headers_by_key("content-type").first.value).to eq("application/simple-message-summary")
      expect(notify.headers_by_key("content-length").first.value.to_i).to eq("state=offline".bytesize)
      expect(notify.body).to eq("state=offline")
    end
  end

  describe ".subscribe?" do
    it "returns true for SUBSCRIBE requests" do
      expect(described_class.subscribe?(subscribe)).to eq(true)
    end

    it "returns false for non-SUBSCRIBE requests" do
      expect(described_class.subscribe?(build_invite_request)).to eq(false)
    end
  end

  describe ".notify?" do
    it "returns true for NOTIFY requests" do
      notify = described_class.build_notify(
        target_uri,
        :event => "presence",
        :subscription_state => "active",
        :from => from_header,
        :to => to_header,
        :call_id => call_id,
        :cseq => 8
      )

      expect(described_class.notify?(notify)).to eq(true)
    end

    it "returns false for non-NOTIFY requests" do
      expect(described_class.notify?(build_invite_request)).to eq(false)
    end
  end

  describe ".subscription_state" do
    it "returns the first Subscription-State token" do
      notify = described_class.build_notify(
        target_uri,
        :event => "presence",
        :subscription_state => "terminated;reason=timeout;retry-after=60",
        :from => from_header,
        :to => to_header,
        :call_id => call_id,
        :cseq => 9
      )

      expect(described_class.subscription_state(notify)).to eq("terminated")
    end

    it "returns nil when the Subscription-State header is absent" do
      expect(described_class.subscription_state(build_invite_request)).to be_nil
    end
  end

  describe ".event_type" do
    it "returns the first Event token" do
      subscribe = described_class.build_subscribe(
        target_uri,
        :event => "presence.winfo;id=42",
        :from => from_header,
        :to => to_header,
        :call_id => call_id,
        :cseq => 10
      )

      expect(described_class.event_type(subscribe)).to eq("presence.winfo")
    end

    it "returns nil when the Event header is absent" do
      expect(described_class.event_type(build_invite_request)).to be_nil
    end
  end
end
