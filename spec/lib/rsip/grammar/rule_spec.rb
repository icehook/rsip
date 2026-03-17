require "spec_helper"

describe RSIP::Grammar::Rule do
  let(:invite_token) { RSIP::Grammar::Token.new("INVITE") }
  let(:bye_token)    { RSIP::Grammar::Token.new("BYE") }
  let(:alpha_token)  { RSIP::Grammar::Token.new(/[A-Za-z]+/) }

  describe "initialization" do
    it "stores the name and definition" do
      rule = RSIP::Grammar::Rule.new("Method", invite_token)
      rule.name.should == "Method"
      rule.definition.should == invite_token
    end

    it "raises ArgumentError when name is not a String" do
      expect { RSIP::Grammar::Rule.new(:Method, invite_token) }.to raise_error(ArgumentError)
    end

    it "raises ArgumentError when definition does not respond to consume" do
      expect { RSIP::Grammar::Rule.new("Method", "not-a-grammar-element") }.to raise_error(ArgumentError)
    end
  end

  describe "wrapping a Token" do
    let(:rule) { RSIP::Grammar::Rule.new("Method", invite_token) }

    it "matches input that satisfies the wrapped token" do
      rule.match?("INVITE sip:bob@biloxi.com SIP/2.0").should be true
    end

    it "does not match input that does not satisfy the wrapped token" do
      rule.match?("BYE sip:bob@biloxi.com SIP/2.0").should be false
    end

    it "delegates consume to the definition" do
      matched, remaining = rule.consume("INVITE sip:alice@atlanta.com")
      matched.should == "INVITE"
      remaining.should == " sip:alice@atlanta.com"
    end

    it "returns nil from consume when no match" do
      rule.consume("OPTIONS sip:alice@atlanta.com").should be_nil
    end
  end

  describe "wrapping a Choice" do
    let(:method_rule) do
      RSIP::Grammar::Rule.new(
        "Method",
        RSIP::Grammar::Choice.new(invite_token, bye_token)
      )
    end

    it "matches INVITE" do
      method_rule.match?("INVITE").should be true
    end

    it "matches BYE" do
      method_rule.match?("BYE").should be true
    end

    it "does not match OPTIONS" do
      method_rule.match?("OPTIONS").should be false
    end
  end

  describe "wrapping a Sequence" do
    let(:sip_version) do
      RSIP::Grammar::Rule.new(
        "SIP-Version",
        RSIP::Grammar::Sequence.new(
          RSIP::Grammar::Token.new("SIP/"),
          RSIP::Grammar::Token.new(/[0-9]+/),
          RSIP::Grammar::Token.new("."),
          RSIP::Grammar::Token.new(/[0-9]+/)
        )
      )
    end

    it "matches a valid SIP version string" do
      sip_version.match?("SIP/2.0").should be true
    end

    it "does not match an incomplete version string" do
      sip_version.match?("SIP/2").should be false
    end

    it "returns the full matched version from consume" do
      matched, remaining = sip_version.consume("SIP/2.0 200 OK")
      matched.should == "SIP/2.0"
      remaining.should == " 200 OK"
    end
  end

  describe "named rule nesting" do
    it "can wrap another Rule" do
      inner = RSIP::Grammar::Rule.new("Alpha", alpha_token)
      outer = RSIP::Grammar::Rule.new("Token", inner)
      outer.match?("REGISTER").should be true
      outer.name.should == "Token"
    end
  end
end
