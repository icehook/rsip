require "spec_helper"

describe RSIP::Grammar::Sequence do
  let(:sip_prefix)  { RSIP::Grammar::Token.new("SIP/") }
  let(:major)       { RSIP::Grammar::Token.new(/[0-9]+/) }
  let(:dot)         { RSIP::Grammar::Token.new(".") }
  let(:minor)       { RSIP::Grammar::Token.new(/[0-9]+/) }

  describe "initialization" do
    it "stores the elements" do
      seq = RSIP::Grammar::Sequence.new(sip_prefix, major)
      seq.elements.should == [sip_prefix, major]
    end

    it "raises ArgumentError when given no elements" do
      expect { RSIP::Grammar::Sequence.new }.to raise_error(ArgumentError)
    end

    it "raises ArgumentError when an element does not respond to consume" do
      expect { RSIP::Grammar::Sequence.new("not-a-grammar-element") }.to raise_error(ArgumentError)
    end
  end

  describe "matching" do
    let(:sip_version) { RSIP::Grammar::Sequence.new(sip_prefix, major, dot, minor) }

    it "matches when all elements are satisfied in order" do
      sip_version.match?("SIP/2.0").should be true
    end

    it "matches when valid input is followed by trailing content" do
      sip_version.match?("SIP/2.0 200 OK").should be true
    end

    it "does not match when the first element fails" do
      sip_version.match?("HTTP/1.1").should be false
    end

    it "does not match when an intermediate element fails" do
      seq = RSIP::Grammar::Sequence.new(
        RSIP::Grammar::Token.new("SIP"),
        RSIP::Grammar::Token.new("/"),
        RSIP::Grammar::Token.new(/[0-9]+/),
        RSIP::Grammar::Token.new("X")
      )
      seq.match?("SIP/2.0").should be false
    end

    it "does not match empty input" do
      sip_version.match?("").should be false
    end

    it "does not match nil" do
      sip_version.match?(nil).should be false
    end
  end

  describe "consume" do
    let(:sip_version) { RSIP::Grammar::Sequence.new(sip_prefix, major, dot, minor) }

    it "returns the full matched string and remaining input on success" do
      matched, remaining = sip_version.consume("SIP/2.0 200 OK")
      matched.should == "SIP/2.0"
      remaining.should == " 200 OK"
    end

    it "returns nil when the sequence does not match" do
      sip_version.consume("HTTP/1.1").should be_nil
    end

    it "returns an empty remaining string when the entire input is consumed" do
      matched, remaining = sip_version.consume("SIP/2.0")
      matched.should == "SIP/2.0"
      remaining.should == ""
    end

    it "returns nil for empty input" do
      sip_version.consume("").should be_nil
    end

    it "returns nil for nil input" do
      sip_version.consume(nil).should be_nil
    end
  end

  describe "nesting" do
    it "supports a Sequence within a Sequence" do
      inner = RSIP::Grammar::Sequence.new(major, dot, minor)
      outer = RSIP::Grammar::Sequence.new(sip_prefix, inner)
      outer.match?("SIP/2.0").should be true
      outer.match?("SIP/10.0").should be true
      outer.match?("HTTP/1.1").should be false
    end

    it "supports a Choice within a Sequence" do
      proto = RSIP::Grammar::Choice.new(
        RSIP::Grammar::Token.new("SIP/"),
        RSIP::Grammar::Token.new("SIPS/")
      )
      seq = RSIP::Grammar::Sequence.new(proto, major, dot, minor)
      seq.match?("SIP/2.0").should be true
      seq.match?("SIPS/2.0").should be true
      seq.match?("HTTP/1.1").should be false
    end

    it "supports a Rule within a Sequence" do
      version_rule = RSIP::Grammar::Rule.new(
        "SIP-Version",
        RSIP::Grammar::Sequence.new(major, dot, minor)
      )
      seq = RSIP::Grammar::Sequence.new(sip_prefix, version_rule)
      seq.match?("SIP/2.0").should be true
    end

    it "supports composing a realistic SIP request-line fragment" do
      # Method SP Request-URI SP SIP-Version (simplified)
      method    = RSIP::Grammar::Token.new(/[A-Z]+/)
      sp        = RSIP::Grammar::Token.new(" ")
      uri       = RSIP::Grammar::Token.new(/sip:[^\s]+/)
      sip_ver   = RSIP::Grammar::Sequence.new(
        RSIP::Grammar::Token.new("SIP/"),
        RSIP::Grammar::Token.new(/[0-9]+\.[0-9]+/)
      )

      request_line = RSIP::Grammar::Sequence.new(method, sp, uri, sp, sip_ver)
      request_line.match?("INVITE sip:bob@biloxi.com SIP/2.0").should be true
      request_line.match?("BYE sip:alice@atlanta.com SIP/2.0").should be true
      request_line.match?("INVITE sip:bob@biloxi.com HTTP/1.1").should be false
    end
  end

  describe "Regexp flag preservation through composition" do
    let(:ci_prefix) { RSIP::Grammar::Token.new(/sip/i) }

    it "preserves the /i flag for a case-insensitive element in a sequence" do
      seq = RSIP::Grammar::Sequence.new(ci_prefix, RSIP::Grammar::Token.new(":"))
      seq.match?("sip:").should be true
      seq.match?("SIP:").should be true
      seq.match?("Sip:").should be true
    end

    it "still rejects input that does not satisfy every element" do
      seq = RSIP::Grammar::Sequence.new(ci_prefix, RSIP::Grammar::Token.new(":"))
      seq.match?("sip/").should be false
    end

    it "returns the correctly cased consumed string" do
      seq = RSIP::Grammar::Sequence.new(ci_prefix, RSIP::Grammar::Token.new(":"))
      matched, remaining = seq.consume("SIP:bob@biloxi.com")
      matched.should == "SIP:"
      remaining.should == "bob@biloxi.com"
    end
  end
end
