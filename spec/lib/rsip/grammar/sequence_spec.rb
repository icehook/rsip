require "spec_helper"

describe RSIP::Grammar::Sequence do
  let(:sip)   { RSIP::Grammar::Token.new("SIP") }
  let(:slash) { RSIP::Grammar::Token.new("/") }
  let(:ver)   { RSIP::Grammar::Token.new("2.0") }

  describe "basic concatenation" do
    let(:seq) { RSIP::Grammar::Sequence.new(sip, slash, ver) }

    it "stores all elements" do
      seq.elements.length.should == 3
    end

    it "matches the exact concatenation" do
      seq.match?("SIP/2.0").should == true
    end

    it "does not match a partial input" do
      seq.match?("SIP/").should == false
    end

    it "does not match input with extra characters" do
      seq.match?("SIP/2.0 ").should == false
    end

    it "does not match an empty string" do
      seq.match?("").should == false
    end

    it "does not match the elements in reverse order" do
      seq.match?("2.0/SIP").should == false
    end
  end

  describe "single-element sequence" do
    let(:seq) { RSIP::Grammar::Sequence.new(RSIP::Grammar::Token.new("INVITE")) }

    it "matches the single element" do
      seq.match?("INVITE").should == true
    end

    it "does not match a different string" do
      seq.match?("BYE").should == false
    end
  end

  describe "sequence over regexp tokens" do
    let(:digit) { RSIP::Grammar::Token.new(:DIGIT, /[0-9]/) }
    let(:dot)   { RSIP::Grammar::Token.new(".") }
    let(:seq)   { RSIP::Grammar::Sequence.new(digit, dot, digit) }

    it "matches digit-dot-digit" do
      seq.match?("1.0").should == true
      seq.match?("2.9").should == true
    end

    it "does not match without the dot" do
      seq.match?("10").should == false
    end

    it "does not match non-digit characters" do
      seq.match?("a.b").should == false
    end
  end

  describe "nested sequences" do
    let(:inner) { RSIP::Grammar::Sequence.new(sip, slash) }
    let(:outer) { RSIP::Grammar::Sequence.new(inner, ver) }

    it "matches the full concatenation" do
      outer.match?("SIP/2.0").should == true
    end

    it "does not match a partial string" do
      outer.match?("SIP/").should == false
    end
  end

  describe "sequence mixed with choice" do
    let(:method) { RSIP::Grammar::Choice.new(RSIP::Grammar::Token.new("INVITE"), RSIP::Grammar::Token.new("BYE")) }
    let(:sp)     { RSIP::Grammar::Token.new(" ") }
    let(:uri)    { RSIP::Grammar::Token.new("sip:u@h") }
    let(:seq)    { RSIP::Grammar::Sequence.new(method, sp, uri) }

    it "matches INVITE followed by a URI" do
      seq.match?("INVITE sip:u@h").should == true
    end

    it "matches BYE followed by a URI" do
      seq.match?("BYE sip:u@h").should == true
    end

    it "does not match an unknown method" do
      seq.match?("OPTIONS sip:u@h").should == false
    end
  end

  describe "#to_regexp" do
    let(:seq) { RSIP::Grammar::Sequence.new(sip, slash, ver) }

    it "returns a Regexp" do
      seq.to_regexp.should be_an_instance_of Regexp
    end

    it "produces a pattern that matches the concatenation" do
      re = /\A(?:#{seq.to_regexp.source})\z/
      ("SIP/2.0"  =~ re).should_not be_nil
      ("SIP/1.0"  =~ re).should     be_nil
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
