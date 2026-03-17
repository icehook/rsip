require "spec_helper"

describe RSIP::Grammar::Choice do
  let(:invite) { RSIP::Grammar::Token.new("INVITE") }
  let(:bye)    { RSIP::Grammar::Token.new("BYE") }
  let(:ack)    { RSIP::Grammar::Token.new("ACK") }
  let(:digit)  { RSIP::Grammar::Token.new(/[0-9]+/) }
  let(:alpha)  { RSIP::Grammar::Token.new(/[A-Za-z]+/) }

  describe "initialization" do
    it "stores alternatives" do
      choice = RSIP::Grammar::Choice.new(invite, bye)
      choice.alternatives.should == [invite, bye]
    end

    it "raises ArgumentError when given no alternatives" do
      expect { RSIP::Grammar::Choice.new }.to raise_error(ArgumentError)
    end

    it "raises ArgumentError when an alternative does not respond to consume" do
      expect { RSIP::Grammar::Choice.new("not-a-grammar-element") }.to raise_error(ArgumentError)
    end
  end

  describe "matching" do
    let(:method_choice) { RSIP::Grammar::Choice.new(invite, bye, ack) }

    it "matches the first alternative" do
      method_choice.match?("INVITE sip:bob@biloxi.com").should be true
    end

    it "matches the second alternative" do
      method_choice.match?("BYE sip:bob@biloxi.com").should be true
    end

    it "matches the third alternative" do
      method_choice.match?("ACK sip:bob@biloxi.com").should be true
    end

    it "does not match when no alternative matches" do
      method_choice.match?("OPTIONS sip:bob@biloxi.com").should be false
    end

    it "does not match empty input" do
      method_choice.match?("").should be false
    end

    it "does not match nil" do
      method_choice.match?(nil).should be false
    end
  end

  describe "consume" do
    let(:choice) { RSIP::Grammar::Choice.new(digit, alpha) }

    it "returns matched string and remaining input for first matching alternative" do
      matched, remaining = RSIP::Grammar::Choice.new(invite, bye).consume("INVITE sip:alice@atlanta.com")
      matched.should == "INVITE"
      remaining.should == " sip:alice@atlanta.com"
    end

    it "returns matched string for the second alternative when first fails" do
      matched, remaining = choice.consume("abc123")
      matched.should == "abc"
      remaining.should == "123"
    end

    it "returns matched digits when digit alternative matches first" do
      matched, remaining = choice.consume("123abc")
      matched.should == "123"
      remaining.should == "abc"
    end

    it "returns nil when no alternative matches" do
      RSIP::Grammar::Choice.new(invite, bye).consume("OPTIONS").should be_nil
    end
  end

  describe "nesting" do
    it "supports a Choice within a Choice" do
      inner = RSIP::Grammar::Choice.new(invite, bye)
      outer = RSIP::Grammar::Choice.new(inner, ack)
      outer.match?("INVITE").should be true
      outer.match?("BYE").should be true
      outer.match?("ACK").should be true
      outer.match?("OPTIONS").should be false
    end

    it "supports a Rule as an alternative" do
      method_rule = RSIP::Grammar::Rule.new("Method", RSIP::Grammar::Choice.new(invite, bye))
      other       = RSIP::Grammar::Token.new("OPTIONS")
      choice      = RSIP::Grammar::Choice.new(method_rule, other)
      choice.match?("INVITE").should be true
      choice.match?("OPTIONS").should be true
      choice.match?("REGISTER").should be false
    end

    it "supports a Sequence as an alternative" do
      sip_seq = RSIP::Grammar::Sequence.new(
        RSIP::Grammar::Token.new("SIP/"),
        RSIP::Grammar::Token.new(/[0-9]+\.[0-9]+/)
      )
      choice = RSIP::Grammar::Choice.new(sip_seq, invite)
      choice.match?("SIP/2.0").should be true
      choice.match?("INVITE").should be true
      choice.match?("BYE").should be false
    end
  end

  describe "Regexp flag preservation through composition" do
    let(:ci_token) { RSIP::Grammar::Token.new(/invite/i) }

    it "preserves the /i flag when a case-insensitive token is an alternative" do
      choice = RSIP::Grammar::Choice.new(ci_token, bye)
      choice.match?("INVITE").should be true
      choice.match?("invite").should be true
      choice.match?("Invite").should be true
    end

    it "still rejects input that matches no alternative" do
      choice = RSIP::Grammar::Choice.new(ci_token, bye)
      choice.match?("OPTIONS").should be false
    end

    it "returns the correctly cased consumed string" do
      choice = RSIP::Grammar::Choice.new(ci_token, bye)
      matched, remaining = choice.consume("INVITE sip:u@h")
      matched.should == "INVITE"
      remaining.should == " sip:u@h"
    end
  end
end
