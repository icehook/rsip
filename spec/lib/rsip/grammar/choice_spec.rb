require "spec_helper"

describe RSIP::Grammar::Choice do
  let(:invite) { RSIP::Grammar::Token.new("INVITE") }
  let(:bye)    { RSIP::Grammar::Token.new("BYE") }
  let(:ack)    { RSIP::Grammar::Token.new("ACK") }

  describe "basic alternation" do
    let(:choice) { RSIP::Grammar::Choice.new(invite, bye, ack) }

    it "stores all alternatives" do
      choice.alternatives.length.should == 3
    end

    it "matches the first alternative" do
      choice.match?("INVITE").should == true
    end

    it "matches the second alternative" do
      choice.match?("BYE").should == true
    end

    it "matches the third alternative" do
      choice.match?("ACK").should == true
    end

    it "does not match a string that is not an alternative" do
      choice.match?("REGISTER").should == false
    end

    it "does not match an empty string" do
      choice.match?("").should == false
    end
  end

  describe "single-alternative choice" do
    let(:choice) { RSIP::Grammar::Choice.new(invite) }

    it "matches its only alternative" do
      choice.match?("INVITE").should == true
    end

    it "does not match another string" do
      choice.match?("BYE").should == false
    end
  end

  describe "choice over regexp tokens" do
    let(:digit) { RSIP::Grammar::Token.new(:DIGIT, /[0-9]/) }
    let(:alpha) { RSIP::Grammar::Token.new(:ALPHA, /[A-Za-z]/) }
    let(:choice) { RSIP::Grammar::Choice.new(digit, alpha) }

    it "matches a digit" do
      choice.match?("5").should == true
    end

    it "matches a letter" do
      choice.match?("z").should == true
    end

    it "does not match a special character" do
      choice.match?("@").should == false
    end
  end

  describe "nested choices" do
    let(:inner)  { RSIP::Grammar::Choice.new(invite, bye) }
    let(:outer)  { RSIP::Grammar::Choice.new(inner, ack) }

    it "matches a value from the inner choice" do
      outer.match?("INVITE").should == true
      outer.match?("BYE").should == true
    end

    it "matches the outer-only alternative" do
      outer.match?("ACK").should == true
    end

    it "does not match an unrelated value" do
      outer.match?("OPTIONS").should == false
    end
  end

  describe "#to_regexp" do
    let(:choice) { RSIP::Grammar::Choice.new(invite, bye) }

    it "returns a Regexp" do
      choice.to_regexp.should be_an_instance_of Regexp
    end

    it "produces a pattern that matches any alternative" do
      re = /\A(?:#{choice.to_regexp.source})\z/
      ("INVITE" =~ re).should_not be_nil
      ("BYE"    =~ re).should_not be_nil
      ("ACK"    =~ re).should     be_nil
    end
  end
end
