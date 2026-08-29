# frozen_string_literal: true

require "spec_helper"

RSpec.describe RSIP::Message::TelURI do
  let(:parser) { RSIP::Message::Parser }

  # ---------------------------------------------------------------------------
  # Global number parsing
  # ---------------------------------------------------------------------------

  describe "global number" do
    subject(:uri) { parser.parse_uri("tel:+14155551212") }

    it "is a TelURI instance" do
      expect(uri).to be_an_instance_of(described_class)
    end

    it "is also a SIPURI (subclass)" do
      expect(uri).to be_a(RSIP::Message::SIPURI)
    end

    it "parses the phone number" do
      expect(uri.phone_number).to eq("+14155551212")
    end

    it "detects global number" do
      expect(uri).to be_global
      expect(uri).not_to be_local
    end

    it "validates via phonelib" do
      expect(uri.valid?).to be(true)
    end

    it "returns E.164 format" do
      expect(uri.to_e164).to eq("+14155551212")
    end

    it "returns country code" do
      expect(uri.country).to eq("US")
    end

    it "returns national format" do
      expect(uri.national_format).to eq("(415) 555-1212")
    end

    it "returns international format" do
      expect(uri.international_format).to eq("+1 415-555-1212")
    end

    it "has nil phone-context" do
      expect(uri.phone_context).to be_nil
    end

    it "has nil isub" do
      expect(uri.isub).to be_nil
    end

    it "has nil extension" do
      expect(uri.extension).to be_nil
    end

    it "has nil tctx" do
      expect(uri.tctx).to be_nil
    end
  end

  # ---------------------------------------------------------------------------
  # Local number with phone-context
  # ---------------------------------------------------------------------------

  describe "local number with phone-context" do
    subject(:uri) { parser.parse_uri("tel:5551234567;phone-context=+1") }

    it "parses the phone number" do
      expect(uri.phone_number).to eq("5551234567")
    end

    it "detects local number" do
      expect(uri).to be_local
      expect(uri).not_to be_global
    end

    it "extracts phone-context parameter" do
      expect(uri.phone_context).to eq("+1")
    end

    it "constructs E.164 from phone-context + number" do
      expect(uri.to_e164).to eq("+15551234567")
    end

    it "has nil isub" do
      expect(uri.isub).to be_nil
    end
  end

  # ---------------------------------------------------------------------------
  # Parameters: isub, ext, tctx
  # ---------------------------------------------------------------------------

  describe "tel URI with isub and ext" do
    subject(:uri) { parser.parse_uri("tel:+14155551212;isub=1234;ext=456") }

    it "parses isub" do
      expect(uri.isub).to eq("1234")
    end

    it "parses extension" do
      expect(uri.extension).to eq("456")
    end

    it "still returns correct phone number" do
      expect(uri.phone_number).to eq("+14155551212")
    end
  end

  describe "tel URI with tctx" do
    subject(:uri) { parser.parse_uri("tel:+14155551212;tctx=trunk-01") }

    it "parses trunk context" do
      expect(uri.tctx).to eq("trunk-01")
    end
  end

  # ---------------------------------------------------------------------------
  # Equality (RFC 3966 Section 6)
  # ---------------------------------------------------------------------------

  describe "equality" do
    it "global numbers equal by E.164" do
      a = parser.parse_uri("tel:+14155551212")
      b = parser.parse_uri("tel:+14155551212")
      expect(a).to eq(b)
    end

    it "global numbers with different params are equal by E.164 (RFC 3966 s.6)" do
      a = parser.parse_uri("tel:+14155551212")
      b = parser.parse_uri("tel:+14155551212;isub=1234")
      # RFC 3966 Section 6: global numbers compare by E.164 only.
      expect(a).to eq(b)
    end

    it "local numbers equal by number + context" do
      a = parser.parse_uri("tel:5551234567;phone-context=+1")
      b = parser.parse_uri("tel:5551234567;phone-context=+1")
      expect(a).to eq(b)
    end

    it "local numbers with different context are not equal" do
      a = parser.parse_uri("tel:5551234567;phone-context=+1")
      b = parser.parse_uri("tel:5551234567;phone-context=+44")
      expect(a).not_to eq(b)
    end

    it "global and local are not equal even when E.164 matches" do
      a = parser.parse_uri("tel:+14155551212")
      b = parser.parse_uri("tel:4155551212;phone-context=+1")
      expect(a).not_to eq(b)
    end
  end

  # ---------------------------------------------------------------------------
  # to_h
  # ---------------------------------------------------------------------------

  describe "#to_h" do
    subject(:hash) { parser.parse_uri("tel:+14155551212;isub=999").to_h }

    it "includes schema" do
      expect(hash["schema"]).to eq("tel")
    end

    it "includes phone_number" do
      expect(hash["phone_number"]).to eq("+14155551212")
    end

    it "includes global flag" do
      expect(hash["global"]).to be(true)
    end

    it "includes isub" do
      expect(hash["isub"]).to eq("999")
    end

    it "includes e164" do
      expect(hash["e164"]).to eq("+14155551212")
    end
  end

  # ---------------------------------------------------------------------------
  # Edge cases
  # ---------------------------------------------------------------------------

  describe "edge cases" do
    it "handles tel URI with no params" do
      uri = parser.parse_uri("tel:+14155551212")
      expect(uri.phone_number).to eq("+14155551212")
    end

    it "handles tel URI with empty params" do
      uri = parser.parse_uri("tel:+14155551212;")
      expect(uri.phone_number).to eq("+14155551212")
    end

    it "handles bare tel: with empty phone number" do
      uri = parser.parse_uri("tel:")
      expect(uri).to be_an_instance_of(described_class)
      expect(uri.phone_number).to be_empty
    end
  end

  # ---------------------------------------------------------------------------
  # SIP URI still works unchanged
  # ---------------------------------------------------------------------------

  describe "SIP URI remains unchanged" do
    it "parses as SIPURI, not TelURI" do
      uri = parser.parse_uri("sip:alice@example.com")
      expect(uri).to be_an_instance_of(RSIP::Message::SIPURI)
      expect(uri).not_to be_an_instance_of(described_class)
    end
  end
end
