require "spec_helper"

include RSIP::Message

describe RSIP::Message::SIPURI do
  describe "#gruu?" do
    it "returns true for a gr param" do
      uri = Parser.parse_uri("sip:alice@example.com;gr")

      expect(uri.gruu?).to eq(true)
      expect(uri.gruu_type).to eq(:gr)
    end

    it "returns true for a pub-gruu param" do
      uri = Parser.parse_uri("sip:alice@example.com;pub-gruu=sip:alice@example.com;gr")

      expect(uri.gruu?).to eq(true)
      expect(uri.pub_gruu).to eq("sip:alice@example.com")
      expect(uri.gruu_type).to eq(:pub)
    end

    it "returns true for a temp-gruu param" do
      uri = Parser.parse_uri("sip:alice@example.com;temp-gruu=sip:tgruu@example.com;gr")

      expect(uri.gruu?).to eq(true)
      expect(uri.temp_gruu).to eq("sip:tgruu@example.com")
      expect(uri.gruu_type).to eq(:temp)
    end

    it "returns false when gruu params are absent" do
      uri = Parser.parse_uri("sip:alice@example.com;transport=tcp")

      expect(uri.gruu?).to eq(false)
      expect(uri.gruu_type).to eq(nil)
    end
  end

  describe "#sip_instance" do
    it "returns the instance id without angle brackets" do
      uri = Parser.parse_uri("sip:alice@example.com;+sip.instance=<urn:uuid:11111111-2222-3333-4444-555555555555>")

      expect(uri.sip_instance).to eq("urn:uuid:11111111-2222-3333-4444-555555555555")
    end

    it "returns the raw value when already unwrapped" do
      uri = Parser.parse_uri("sip:alice@example.com;+sip.instance=urn:uuid:11111111-2222-3333-4444-555555555555")

      expect(uri.sip_instance).to eq("urn:uuid:11111111-2222-3333-4444-555555555555")
    end
  end

  describe "#reg_id" do
    it "returns the reg-id as an integer" do
      uri = Parser.parse_uri("sip:alice@example.com;reg-id=7")

      expect(uri.reg_id).to eq(7)
    end

    it "returns nil when reg-id is absent" do
      uri = Parser.parse_uri("sip:alice@example.com")

      expect(uri.reg_id).to eq(nil)
    end
  end

  describe ".gruu_contact" do
    it "builds a gruu contact with wrapped instance id and reg-id" do
      uri = SIPURI.gruu_contact("sip:alice@example.com;transport=tcp",
                                instance_id: "urn:uuid:11111111-2222-3333-4444-555555555555",
                                reg_id: 9)

      expect(uri).to be_a(SIPURI)
      expect(uri.params["+sip.instance"]).to eq("<urn:uuid:11111111-2222-3333-4444-555555555555>")
      expect(uri.sip_instance).to eq("urn:uuid:11111111-2222-3333-4444-555555555555")
      expect(uri.params["reg-id"]).to eq("9")
      expect(uri.reg_id).to eq(9)
      expect(uri.full).to eq("sip:alice@example.com;transport=tcp;+sip.instance=%3Curn:uuid:11111111-2222-3333-4444-555555555555%3E;reg-id=9")
    end

    it "preserves wrapped instance ids and omits reg-id when nil" do
      uri = SIPURI.gruu_contact("sip:alice@example.com;gr",
                                instance_id: "<urn:uuid:11111111-2222-3333-4444-555555555555>")

      expect(uri.params["+sip.instance"]).to eq("<urn:uuid:11111111-2222-3333-4444-555555555555>")
      expect(uri.reg_id).to eq(nil)
      expect(uri.gruu?).to eq(true)
      expect(uri.gruu_type).to eq(:gr)
    end
  end

  describe "#regenerate" do
    it "preserves gruu-related params by default" do
      uri = Parser.parse_uri("sip:alice@example.com;pub-gruu=sip:alice@example.com;gr;+sip.instance=<urn:uuid:11111111-2222-3333-4444-555555555555>;reg-id=4")
      regenerated = uri.regenerate(host: "example.net")

      expect(regenerated.pub_gruu).to eq("sip:alice@example.com")
      expect(regenerated.sip_instance).to eq("urn:uuid:11111111-2222-3333-4444-555555555555")
      expect(regenerated.reg_id).to eq(4)
      expect(regenerated.gruu_type).to eq(:pub)
      expect(regenerated.full).to eq("sip:alice@example.net;pub-gruu=sip:alice@example.com;gr;+sip.instance=%3Curn:uuid:11111111-2222-3333-4444-555555555555%3E;reg-id=4")
    end
  end
end
