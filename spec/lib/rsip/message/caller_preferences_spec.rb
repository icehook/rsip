require "spec_helper"

include RSIP::Message

describe RSIP::Message::CallerPreferences do
  def contact(uri = "sip:alice@192.0.2.10")
    Message::Parser.parse_uri(uri)
  end

  def accept(features, require_flag: false, explicit_flag: false)
    params = {}
    features.each { |tag, value| params[tag] = value }
    params["require"] = "true" if require_flag
    params["explicit"] = "true" if explicit_flag
    { "uri" => "sip:alice@192.0.2.10", "params" => params }
  end

  describe ".matches?" do
    # RFC 3841 Section 7.2.4: tokens are compared case-insensitively.
    it "matches when every predicate tag is present with an equal token value" do
      alice = contact("sip:alice@192.0.2.10;+audio;+class=Business")

      expect(CallerPreferences.matches?(alice, accept({ "+class" => "business" }))).to eq(true)
    end

    it "does not match when a predicate tag is absent" do
      alice = contact("sip:alice@192.0.2.10;+audio")

      expect(CallerPreferences.matches?(alice, accept({ "+video" => "true" }))).to eq(false)
    end

    # RFC 3841 Section 7.2.4: angle brackets inside the value mean a case-sensitive
    # string comparison.
    it "compares an angle-bracketed value case-sensitively" do
      alice = contact('sip:alice@192.0.2.10;+sip.instance="<urn:uuid:ABC>"')

      expect(CallerPreferences.matches?(alice, accept({ "+sip.instance" => "<urn:uuid:ABC>" }))).to eq(true)
      expect(CallerPreferences.matches?(alice, accept({ "+sip.instance" => "<urn:uuid:abc>" }))).to eq(false)
    end

    # RFC 3841 Section 7.2.4: numeric values are compared with the mathematical
    # operators carried in the predicate.
    it "compares numeric values with the predicate operator" do
      alice = contact("sip:alice@192.0.2.10;+version=3")

      expect(CallerPreferences.matches?(alice, accept({ "+version" => ">=2" }))).to eq(true)
      expect(CallerPreferences.matches?(alice, accept({ "+version" => ">3" }))).to eq(false)
    end
  end

  describe ".reject_match?" do
    # RFC 3841 Section 7.2.4: a Reject-Contact predicate that filters a tag absent
    # from the contact is discarded.
    it "discards a reject predicate whose tag the contact does not carry" do
      alice = contact("sip:alice@192.0.2.10;+audio")

      expect(CallerPreferences.reject_match?(alice, accept({ "+video" => "true" }))).to eq(false)
    end

    # RFC 3841 Section 7.2.4: one absent tag discards the whole predicate, so a
    # contact that advertises only the remaining tags is not excluded.
    it "discards a reject predicate with one tag the contact lacks" do
      alice = contact("sip:alice@192.0.2.10;+audio")

      expect(CallerPreferences.reject_match?(alice, accept({ "+audio" => "true", "+video" => "true" }))).to eq(false)
    end

    it "matches a reject predicate the contact satisfies" do
      alice = contact("sip:alice@192.0.2.10;+audio;+class=business")

      expect(CallerPreferences.reject_match?(alice, accept({ "+class" => "business" }))).to eq(true)
    end
  end

  describe ".candidate?" do
    # RFC 3841 Section 7.2.4: a partial match with the require flag drops the
    # contact, while without require the contact stays in the target set.
    it "drops a partial match only when require is set" do
      alice = contact("sip:alice@192.0.2.10;+audio")

      expect(CallerPreferences.candidate?(alice, accept({ "+audio" => "true", "+video" => "true" }, :require_flag => true))).to eq(false)
      expect(CallerPreferences.candidate?(alice, accept({ "+audio" => "true", "+video" => "true" }))).to eq(true)
    end

    it "drops a contact any reject predicate matches" do
      alice = contact("sip:alice@192.0.2.10;+audio")

      expect(CallerPreferences.candidate?(alice, accept({ "+audio" => "true" }), :rejects => [accept({ "+audio" => "true" })])).to eq(false)
    end
  end
end
