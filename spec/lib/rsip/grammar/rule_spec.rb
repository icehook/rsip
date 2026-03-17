require "spec_helper"

describe RSIP::Grammar::Rule do
  let(:invite_token) { RSIP::Grammar::Token.new("INVITE") }
  let(:bye_token)    { RSIP::Grammar::Token.new("BYE") }

  describe "rule wrapping a token" do
    let(:rule) { RSIP::Grammar::Rule.new(:RequestMethod, invite_token) }

    it "stores the name" do
      rule.name.should == :RequestMethod
    end

    it "stores the definition" do
      rule.definition.should == invite_token
    end

    it "matches when the token matches" do
      rule.match?("INVITE").should == true
    end

    it "does not match when the token does not match" do
      rule.match?("BYE").should == false
    end
  end

  describe "rule wrapping a choice" do
    let(:choice) { RSIP::Grammar::Choice.new(invite_token, bye_token) }
    let(:rule)   { RSIP::Grammar::Rule.new(:Method, choice) }

    it "has a string name" do
      RSIP::Grammar::Rule.new("Method", choice).name.should == "Method"
    end

    it "matches any alternative from the choice" do
      rule.match?("INVITE").should == true
      rule.match?("BYE").should == true
    end

    it "does not match an unlisted method" do
      rule.match?("OPTIONS").should == false
    end
  end

  describe "rule wrapping a sequence" do
    let(:seq)  { RSIP::Grammar::Sequence.new(RSIP::Grammar::Token.new("SIP"), RSIP::Grammar::Token.new("/"), RSIP::Grammar::Token.new("2.0")) }
    let(:rule) { RSIP::Grammar::Rule.new(:"SIP-Version", seq) }

    it "matches the concatenated string" do
      rule.match?("SIP/2.0").should == true
    end

    it "does not match a partial string" do
      rule.match?("SIP/").should == false
    end
  end

  describe "rule wrapping another rule (composition)" do
    let(:inner) { RSIP::Grammar::Rule.new(:TokenA, invite_token) }
    let(:outer) { RSIP::Grammar::Rule.new(:TokenB, inner) }

    it "delegates matching to the inner rule" do
      outer.match?("INVITE").should == true
      outer.match?("BYE").should == false
    end
  end

  describe "#to_regexp" do
    let(:rule) { RSIP::Grammar::Rule.new(:Method, invite_token) }

    it "returns a Regexp" do
      rule.to_regexp.should be_an_instance_of Regexp
    end

    it "returns the same regexp as the definition" do
      rule.to_regexp.source.should == invite_token.to_regexp.source
    end

    it "can be embedded in a Choice" do
      method_rule = RSIP::Grammar::Rule.new(:Method, RSIP::Grammar::Choice.new(invite_token, bye_token))
      outer = RSIP::Grammar::Choice.new(method_rule, RSIP::Grammar::Token.new("ACK"))

      outer.match?("INVITE").should == true
      outer.match?("BYE").should    == true
      outer.match?("ACK").should    == true
      outer.match?("FOO").should    == false
    end
  end
end
