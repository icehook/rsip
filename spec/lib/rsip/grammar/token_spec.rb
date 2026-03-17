require "spec_helper"

describe RSIP::Grammar::Token do
  describe "literal matching" do
    let(:token) { RSIP::Grammar::Token.new("INVITE") }

    it "matches input that starts with the literal" do
      token.match?("INVITE sip:bob@biloxi.com SIP/2.0").should be true
    end

    it "matches input that equals the literal exactly" do
      token.match?("INVITE").should be true
    end

    it "does not match input that does not start with the literal" do
      token.match?("BYE sip:bob@biloxi.com SIP/2.0").should be false
    end

    it "does not match an empty string" do
      token.match?("").should be false
    end

    it "does not match nil" do
      token.match?(nil).should be false
    end

    it "returns matched string and remaining input from consume" do
      matched, remaining = token.consume("INVITE sip:bob@biloxi.com")
      matched.should == "INVITE"
      remaining.should == " sip:bob@biloxi.com"
    end

    it "returns nil from consume when no match" do
      token.consume("BYE sip:bob@example.com").should be_nil
    end

    it "returns nil from consume for empty input" do
      token.consume("").should be_nil
    end

    it "returns nil from consume for nil input" do
      token.consume(nil).should be_nil
    end
  end

  describe "character class (Regexp) matching" do
    let(:alpha_token) { RSIP::Grammar::Token.new(/[A-Za-z]+/) }
    let(:digit_token) { RSIP::Grammar::Token.new(/[0-9]+/) }
    let(:single_char) { RSIP::Grammar::Token.new(/[A-Z]/) }

    it "matches input starting with alphabetic characters" do
      alpha_token.match?("INVITE").should be true
    end

    it "matches input starting with digits" do
      digit_token.match?("200 OK").should be true
    end

    it "does not match when input does not start with the character class" do
      digit_token.match?("OK").should be false
    end

    it "does not match nil" do
      alpha_token.match?(nil).should be false
    end

    it "does not match empty string" do
      alpha_token.match?("").should be false
    end

    it "returns matched string and remaining input from consume" do
      matched, remaining = alpha_token.consume("INVITE sip:bob")
      matched.should == "INVITE"
      remaining.should == " sip:bob"
    end

    it "returns nil from consume when no match" do
      digit_token.consume("OK").should be_nil
    end

    it "does not match a regexp that starts mid-string" do
      single_char.match?("1A").should be false
    end

    it "handles case-insensitive regexp flags" do
      ci_token = RSIP::Grammar::Token.new(/invite/i)
      ci_token.match?("INVITE").should be true
      ci_token.match?("invite").should be true
    end
  end

  describe "initialization" do
    it "accepts a String value" do
      expect { RSIP::Grammar::Token.new("ACK") }.not_to raise_error
    end

    it "accepts a Regexp value" do
      expect { RSIP::Grammar::Token.new(/[A-Z]+/) }.not_to raise_error
    end

    it "raises ArgumentError for an unsupported value type" do
      expect { RSIP::Grammar::Token.new(42) }.to raise_error(ArgumentError)
    end

    it "exposes the value via attr_reader" do
      token = RSIP::Grammar::Token.new("BYE")
      token.value.should == "BYE"
    end
  end
end
