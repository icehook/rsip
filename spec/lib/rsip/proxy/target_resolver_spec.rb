require "spec_helper"

RSpec.describe RSIP::Proxy::TargetResolver do
  SIMPLE_INVITE = "INVITE sip:bob@biloxi.com SIP/2.0\r\nVia: SIP/2.0/UDP pc33.atlanta.com;branch=z9hG4bK776asdhds\r\nMax-Forwards: 70\r\nTo: Bob <sip:bob@biloxi.com>\r\nFrom: Alice <sip:alice@atlanta.com>;tag=1928301774\r\nCall-ID: a84b4c76e66710@pc33.atlanta.com\r\nCSeq: 314159 INVITE\r\nContact: <sip:alice@pc33.atlanta.com>\r\nContent-Length: 0\r\n\r\n"

  MADDR_INVITE = "INVITE sip:bob@biloxi.com;maddr=239.255.255.1 SIP/2.0\r\nVia: SIP/2.0/UDP pc33.atlanta.com;branch=z9hG4bK776asdhds\r\nMax-Forwards: 70\r\nTo: Bob <sip:bob@biloxi.com>\r\nFrom: Alice <sip:alice@atlanta.com>;tag=1928301774\r\nCall-ID: a84b4c76e66710@pc33.atlanta.com\r\nCSeq: 314159 INVITE\r\nContact: <sip:alice@pc33.atlanta.com>\r\nContent-Length: 0\r\n\r\n"

  let(:request)       { RSIP::Message.parse(SIMPLE_INVITE) }
  let(:maddr_request) { RSIP::Message.parse(MADDR_INVITE) }

  describe ".determine_targets" do
    context "without a location_service" do
      it "returns the Request-URI as the sole target" do
        targets = described_class.determine_targets(request)
        expect(targets).to eq(["sip:bob@biloxi.com"])
      end
    end

    context "with a location_service that returns contacts" do
      it "returns the contacts from the location service" do
        contacts = ["sip:bob@192.0.2.4", "sip:bob@192.0.2.5"]
        location_service = ->(_uri) { contacts }

        targets = described_class.determine_targets(request, :location_service => location_service)
        expect(targets).to eq(contacts)
      end
    end

    context "with a location_service returning nil" do
      it "falls back to the Request-URI" do
        location_service = ->(_uri) { nil }

        targets = described_class.determine_targets(request, :location_service => location_service)
        expect(targets).to eq(["sip:bob@biloxi.com"])
      end
    end

    context "with a location_service returning an empty array" do
      it "falls back to the Request-URI" do
        location_service = ->(_uri) { [] }

        targets = described_class.determine_targets(request, :location_service => location_service)
        expect(targets).to eq(["sip:bob@biloxi.com"])
      end
    end

    context "when the Request-URI has an maddr parameter" do
      it "returns the maddr value as the sole target" do
        targets = described_class.determine_targets(maddr_request)
        expect(targets).to eq(["239.255.255.1"])
      end

      it "ignores the location_service when maddr is present" do
        location_service = ->(_uri) { ["sip:bob@192.0.2.4"] }

        targets = described_class.determine_targets(maddr_request, :location_service => location_service)
        expect(targets).to eq(["239.255.255.1"])
      end
    end

    context "location_service is called with the request URI string" do
      it "passes the full Request-URI string to the location_service" do
        received_uri = nil
        location_service = ->(uri) { received_uri = uri; nil }

        described_class.determine_targets(request, :location_service => location_service)
        expect(received_uri).to eq("sip:bob@biloxi.com")
      end
    end
  end
end
