require "spec_helper"

describe RSIP::Grammar::Token do
  describe "anonymous literal token" do
    let(:token) { RSIP::Grammar::Token.new("INVITE") }

    it "has no name" do
      token.name.should be_nil
    end

    it "stores the literal as the pattern" do
      token.pattern.should == "INVITE"
    end

    it "matches an identical input string" do
      token.match?("INVITE").should == true
    end

    it "does not match a different string" do
      token.match?("BYE").should == false
    end

    it "does not match a partial input" do
      token.match?("INVIT").should == false
    end

    it "does not match an empty string" do
      token.match?("").should == false
    end

    it "is case-sensitive" do
      token.match?("invite").should == false
    end
  end

  describe "named literal token" do
    let(:token) { RSIP::Grammar::Token.new(:CRLF, "\r\n") }

    it "stores the symbolic name" do
      token.name.should == :CRLF
    end

    it "stores the literal pattern" do
      token.pattern.should == "\r\n"
    end

    it "matches the CRLF sequence" do
      token.match?("\r\n").should == true
    end

    it "does not match a bare newline" do
      token.match?("\n").should == false
    end
  end

  describe "named regexp (character-class) token" do
    let(:token) { RSIP::Grammar::Token.new(:WSP, /[ \t]/) }

    it "stores the symbolic name" do
      token.name.should == :WSP
    end

    it "matches a space" do
      token.match?(" ").should == true
    end

    it "matches a tab" do
      token.match?("\t").should == true
    end

    it "does not match a letter" do
      token.match?("a").should == false
    end
  end

  describe "anonymous regexp token" do
    let(:token) { RSIP::Grammar::Token.new(/\d+/) }

    it "has no name" do
      token.name.should be_nil
    end

    it "matches a digit string" do
      token.match?("404").should == true
    end

    it "does not match a non-digit string" do
      token.match?("abc").should == false
    end

    it "does not match an empty string" do
      token.match?("").should == false
    end
  end

  describe "#to_regexp" do
    it "returns a Regexp for a string pattern" do
      RSIP::Grammar::Token.new("SIP").to_regexp.should be_an_instance_of Regexp
    end

    it "returns a Regexp for a Regexp pattern" do
      RSIP::Grammar::Token.new(:ALPHA, /[A-Za-z]/).to_regexp.should be_an_instance_of Regexp
    end

    it "escapes special regex characters in literal patterns" do
      token = RSIP::Grammar::Token.new("SIP/2.0")
      token.match?("SIP/2.0").should == true
      token.match?("SIPx2X0").should == false
    end

    it "raises SIPParserError for an unsupported pattern type" do
      token = RSIP::Grammar::Token.new(:BAD, 42)
      expect { token.to_regexp }.to raise_error(RSIP::SIPParserError)
    end
  end
end
