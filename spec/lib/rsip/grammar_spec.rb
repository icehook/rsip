require "spec_helper"

describe RSIP::Grammar do
  describe "PatternRule" do
    let(:rule) { RSIP::Grammar::PatternRule.new(:test_rule, /\AHELLO\z/, "Test rule") }

    it "stores name as symbol" do
      rule.name.should == :test_rule
    end

    it "stores description" do
      rule.description.should == "Test rule"
    end

    it "stores pattern as Regexp" do
      rule.pattern.should be_a Regexp
    end

    it "accepts a Regexp directly" do
      r = RSIP::Grammar::PatternRule.new(:r, /\Afoo\z/)
      r.match?("foo").should be true
    end

    it "accepts a string pattern and converts to Regexp" do
      r = RSIP::Grammar::PatternRule.new(:r, "\\Afoo\\z")
      r.match?("foo").should be true
    end

    it "enforces full-string matching even for unanchored input patterns" do
      r = RSIP::Grammar::PatternRule.new(:r, /foo/)
      r.match?("foo").should be true
      r.match?("foobar").should be false
      r.match?("barfoo").should be false
    end

    it "stores the pattern as an anchored Regexp" do
      r = RSIP::Grammar::PatternRule.new(:r, /foo/)
      r.pattern.source.should start_with("\\A(?:")
      r.pattern.source.should end_with(")\\z")
    end

    describe "#match?" do
      it "returns true when the full input matches" do
        rule.match?("HELLO").should be true
      end

      it "returns false when input does not match" do
        rule.match?("HELLO WORLD").should be false
      end

      it "converts non-string input to string before matching" do
        r = RSIP::Grammar::PatternRule.new(:r, /\A123\z/)
        r.match?(123).should be true
      end
    end

    describe "#match" do
      it "returns a MatchData object on success" do
        rule.match("HELLO").should be_a MatchData
      end

      it "returns nil on failure" do
        rule.match("NOPE").should be_nil
      end

      it "does not match a substring" do
        r = RSIP::Grammar::PatternRule.new(:r, /foo/)
        r.match("foobar").should be_nil
      end
    end
  end

  describe ".define_rule / .rule / .validate" do
    before do
      RSIP::Grammar.define_rule(:temp_rule, /\A\d{3}\z/, "3-digit test")
    end

    after do
      RSIP::Grammar::RULES.delete(:temp_rule)
    end

    it "registers the rule under the given name" do
      RSIP::Grammar.rule(:temp_rule).should be_a RSIP::Grammar::PatternRule
    end

    it "returns the PatternRule from define_rule" do
      r = RSIP::Grammar.define_rule(:temp_rule2, /\Afoo\z/)
      r.should be_a RSIP::Grammar::PatternRule
      RSIP::Grammar::RULES.delete(:temp_rule2)
    end

    it "returns nil for unknown rule names" do
      RSIP::Grammar.rule(:nonexistent_rule_xyz).should be_nil
    end

    it "validates matching input" do
      RSIP::Grammar.validate(:temp_rule, "404").should be true
    end

    it "rejects non-matching input" do
      RSIP::Grammar.validate(:temp_rule, "abcd").should be false
    end

    it "returns false for unregistered rule names" do
      RSIP::Grammar.validate(:totally_unknown_rule, "anything").should be false
    end

    it "accepts symbol rule names" do
      RSIP::Grammar.validate(:temp_rule, "200").should be true
    end
  end

  describe "registered rules" do
    it "has a :sip_version rule registered" do
      RSIP::Grammar.rule(:sip_version).should_not be_nil
    end

    it "has a :method rule registered" do
      RSIP::Grammar.rule(:method).should_not be_nil
    end

    it "has a :method_strict rule registered" do
      RSIP::Grammar.rule(:method_strict).should_not be_nil
    end

    it "has a :status_code rule registered" do
      RSIP::Grammar.rule(:status_code).should_not be_nil
    end

    it "has a :reason_phrase rule registered" do
      RSIP::Grammar.rule(:reason_phrase).should_not be_nil
    end

    it "has a :field_name rule registered" do
      RSIP::Grammar.rule(:field_name).should_not be_nil
    end

    it "has a :message_header rule registered" do
      RSIP::Grammar.rule(:message_header).should_not be_nil
    end

    it "has a :request_line rule registered" do
      RSIP::Grammar.rule(:request_line).should_not be_nil
    end

    it "has a :status_line rule registered" do
      RSIP::Grammar.rule(:status_line).should_not be_nil
    end
  end
end

describe RSIP::Grammar::SIPGrammar do
  # --- SIP-Version ---
  describe "SIP_VERSION_PATTERN" do
    it "matches SIP/2.0" do
      RSIP::Grammar::SIPGrammar::SIP_VERSION_PATTERN.should match("SIP/2.0")
    end

    it "captures major and minor version digits" do
      m = "SIP/2.0".match(RSIP::Grammar::SIPGrammar::SIP_VERSION_PATTERN)
      m[1].should == "2"
      m[2].should == "0"
    end

    it "rejects lowercase sip/2.0" do
      RSIP::Grammar::SIPGrammar::SIP_VERSION_PATTERN.should_not match("sip/2.0")
    end

    it "rejects SIP/2.0 with trailing content" do
      RSIP::Grammar::SIPGrammar::SIP_VERSION_PATTERN.should_not match("SIP/2.0 extra")
    end

    it "rejects SIP without slash and version" do
      RSIP::Grammar::SIPGrammar::SIP_VERSION_PATTERN.should_not match("SIP")
    end
  end

  describe "CANONICAL_SIP_VERSION" do
    it "is SIP/2.0" do
      RSIP::Grammar::SIPGrammar::CANONICAL_SIP_VERSION.should == "SIP/2.0"
    end
  end

  # --- Methods ---
  describe "CORE_METHODS" do
    it "includes the six RFC 3261 core methods" do
      %w[INVITE ACK BYE CANCEL REGISTER OPTIONS].each do |m|
        RSIP::Grammar::SIPGrammar::CORE_METHODS.should include(m)
      end
    end

    it "is frozen" do
      RSIP::Grammar::SIPGrammar::CORE_METHODS.should be_frozen
    end
  end

  describe "EXTENDED_METHODS" do
    it "includes common extension methods" do
      %w[REFER SUBSCRIBE NOTIFY INFO PRACK UPDATE MESSAGE PUBLISH].each do |m|
        RSIP::Grammar::SIPGrammar::EXTENDED_METHODS.should include(m)
      end
    end

    it "is frozen" do
      RSIP::Grammar::SIPGrammar::EXTENDED_METHODS.should be_frozen
    end
  end

  describe "STANDARD_METHODS" do
    it "is the union of CORE_METHODS and EXTENDED_METHODS" do
      expected = RSIP::Grammar::SIPGrammar::CORE_METHODS + RSIP::Grammar::SIPGrammar::EXTENDED_METHODS
      RSIP::Grammar::SIPGrammar::STANDARD_METHODS.should == expected
    end

    it "is frozen" do
      RSIP::Grammar::SIPGrammar::STANDARD_METHODS.should be_frozen
    end
  end

  describe "STRICT_METHOD_PATTERN" do
    it "matches all STANDARD_METHODS" do
      RSIP::Grammar::SIPGrammar::STANDARD_METHODS.each do |m|
        RSIP::Grammar::SIPGrammar::STRICT_METHOD_PATTERN.should match(m)
      end
    end

    it "rejects unknown method tokens" do
      RSIP::Grammar::SIPGrammar::STRICT_METHOD_PATTERN.should_not match("FOOBAR")
    end

    it "rejects lowercase method names" do
      RSIP::Grammar::SIPGrammar::STRICT_METHOD_PATTERN.should_not match("invite")
    end
  end

  describe "LENIENT_METHOD_PATTERN" do
    it "matches all STANDARD_METHODS" do
      RSIP::Grammar::SIPGrammar::STANDARD_METHODS.each do |m|
        RSIP::Grammar::SIPGrammar::LENIENT_METHOD_PATTERN.should match(m)
      end
    end

    it "matches custom extension methods" do
      RSIP::Grammar::SIPGrammar::LENIENT_METHOD_PATTERN.should match("FOOBAR")
    end

    it "rejects empty string" do
      RSIP::Grammar::SIPGrammar::LENIENT_METHOD_PATTERN.should_not match("")
    end

    it "rejects strings with spaces" do
      RSIP::Grammar::SIPGrammar::LENIENT_METHOD_PATTERN.should_not match("FOO BAR")
    end
  end

  # --- Status Codes ---
  describe "STATUS_CODE_PATTERN" do
    it "matches 3-digit codes" do
      %w[100 200 301 404 500 603].each do |code|
        RSIP::Grammar::SIPGrammar::STATUS_CODE_PATTERN.should match(code)
      end
    end

    it "rejects 2-digit codes" do
      RSIP::Grammar::SIPGrammar::STATUS_CODE_PATTERN.should_not match("99")
    end

    it "rejects 4-digit codes" do
      RSIP::Grammar::SIPGrammar::STATUS_CODE_PATTERN.should_not match("1000")
    end

    it "rejects non-numeric codes" do
      RSIP::Grammar::SIPGrammar::STATUS_CODE_PATTERN.should_not match("abc")
    end
  end

  describe "status code class ranges" do
    it "INFORMATIONAL_CODES covers 1xx" do
      RSIP::Grammar::SIPGrammar::INFORMATIONAL_CODES.should include(100)
      RSIP::Grammar::SIPGrammar::INFORMATIONAL_CODES.should include(180)
      RSIP::Grammar::SIPGrammar::INFORMATIONAL_CODES.should_not include(200)
    end

    it "SUCCESS_CODES covers 2xx" do
      RSIP::Grammar::SIPGrammar::SUCCESS_CODES.should include(200)
      RSIP::Grammar::SIPGrammar::SUCCESS_CODES.should_not include(300)
    end

    it "REDIRECTION_CODES covers 3xx" do
      RSIP::Grammar::SIPGrammar::REDIRECTION_CODES.should include(301)
      RSIP::Grammar::SIPGrammar::REDIRECTION_CODES.should include(302)
      RSIP::Grammar::SIPGrammar::REDIRECTION_CODES.should_not include(400)
    end

    it "CLIENT_ERROR_CODES covers 4xx" do
      RSIP::Grammar::SIPGrammar::CLIENT_ERROR_CODES.should include(404)
      RSIP::Grammar::SIPGrammar::CLIENT_ERROR_CODES.should include(486)
      RSIP::Grammar::SIPGrammar::CLIENT_ERROR_CODES.should_not include(500)
    end

    it "SERVER_ERROR_CODES covers 5xx" do
      RSIP::Grammar::SIPGrammar::SERVER_ERROR_CODES.should include(500)
      RSIP::Grammar::SIPGrammar::SERVER_ERROR_CODES.should include(503)
      RSIP::Grammar::SIPGrammar::SERVER_ERROR_CODES.should_not include(600)
    end

    it "GLOBAL_FAILURE_CODES covers 6xx" do
      RSIP::Grammar::SIPGrammar::GLOBAL_FAILURE_CODES.should include(600)
      RSIP::Grammar::SIPGrammar::GLOBAL_FAILURE_CODES.should include(603)
      RSIP::Grammar::SIPGrammar::GLOBAL_FAILURE_CODES.should_not include(700)
    end

    it "VALID_STATUS_RANGE covers 100-699" do
      RSIP::Grammar::SIPGrammar::VALID_STATUS_RANGE.should include(100)
      RSIP::Grammar::SIPGrammar::VALID_STATUS_RANGE.should include(699)
      RSIP::Grammar::SIPGrammar::VALID_STATUS_RANGE.should_not include(99)
      RSIP::Grammar::SIPGrammar::VALID_STATUS_RANGE.should_not include(700)
    end
  end

  describe "REASON_PHRASE_PATTERN" do
    it "matches typical reason phrases" do
      %w[OK Trying Ringing].each do |phrase|
        RSIP::Grammar::SIPGrammar::REASON_PHRASE_PATTERN.should match(phrase)
      end
    end

    it "matches reason phrases with spaces" do
      RSIP::Grammar::SIPGrammar::REASON_PHRASE_PATTERN.should match("Not Found")
      RSIP::Grammar::SIPGrammar::REASON_PHRASE_PATTERN.should match("Moved Temporarily")
    end

    it "matches empty reason phrase" do
      RSIP::Grammar::SIPGrammar::REASON_PHRASE_PATTERN.should match("")
    end

    it "rejects strings containing bare CR or LF" do
      RSIP::Grammar::SIPGrammar::REASON_PHRASE_PATTERN.should_not match("Bad\rReason")
      RSIP::Grammar::SIPGrammar::REASON_PHRASE_PATTERN.should_not match("Bad\nReason")
    end
  end

  # --- Header Fields ---
  describe "FIELD_NAME_PATTERN" do
    it "matches standard header names" do
      %w[Via From To Contact Call-ID CSeq Content-Type Content-Length].each do |h|
        RSIP::Grammar::SIPGrammar::FIELD_NAME_PATTERN.should match(h)
      end
    end

    it "matches compact header names" do
      %w[v f t m i c l k e s].each do |h|
        RSIP::Grammar::SIPGrammar::FIELD_NAME_PATTERN.should match(h)
      end
    end

    it "rejects names containing spaces" do
      RSIP::Grammar::SIPGrammar::FIELD_NAME_PATTERN.should_not match("Content Type")
    end

    it "rejects empty string" do
      RSIP::Grammar::SIPGrammar::FIELD_NAME_PATTERN.should_not match("")
    end
  end

  describe "MESSAGE_HEADER_PATTERN" do
    it "matches well-formed header lines" do
      RSIP::Grammar::SIPGrammar::MESSAGE_HEADER_PATTERN.should match("Via: SIP/2.0/UDP 10.0.0.1:5060")
      RSIP::Grammar::SIPGrammar::MESSAGE_HEADER_PATTERN.should match("Content-Length: 0")
      RSIP::Grammar::SIPGrammar::MESSAGE_HEADER_PATTERN.should match("v: SIP/2.0/UDP 10.0.0.1")
    end

    it "rejects lines without a colon" do
      RSIP::Grammar::SIPGrammar::MESSAGE_HEADER_PATTERN.should_not match("ViaWithoutColon")
    end

    it "rejects lines starting with spaces" do
      RSIP::Grammar::SIPGrammar::MESSAGE_HEADER_PATTERN.should_not match(" Via: SIP/2.0/UDP 10.0.0.1")
    end
  end

  # --- Request-Line ---
  describe "REQUEST_LINE_PATTERN" do
    it "matches well-formed request lines" do
      RSIP::Grammar::SIPGrammar::REQUEST_LINE_PATTERN.should match("INVITE sip:user@example.com SIP/2.0")
      RSIP::Grammar::SIPGrammar::REQUEST_LINE_PATTERN.should match("REGISTER sip:example.com SIP/2.0")
      RSIP::Grammar::SIPGrammar::REQUEST_LINE_PATTERN.should match("BYE sip:user@example.com SIP/2.0")
    end

    it "matches request lines with trailing CRLF" do
      RSIP::Grammar::SIPGrammar::REQUEST_LINE_PATTERN.should match("INVITE sip:user@example.com SIP/2.0\r\n")
    end

    it "rejects lines missing the URI" do
      RSIP::Grammar::SIPGrammar::REQUEST_LINE_PATTERN.should_not match("INVITE SIP/2.0")
    end

    it "rejects lines missing SIP-Version" do
      RSIP::Grammar::SIPGrammar::REQUEST_LINE_PATTERN.should_not match("INVITE sip:user@example.com")
    end
  end

  # --- Status-Line ---
  describe "STATUS_LINE_PATTERN" do
    it "matches well-formed status lines" do
      RSIP::Grammar::SIPGrammar::STATUS_LINE_PATTERN.should match("SIP/2.0 200 OK")
      RSIP::Grammar::SIPGrammar::STATUS_LINE_PATTERN.should match("SIP/2.0 404 Not Found")
      RSIP::Grammar::SIPGrammar::STATUS_LINE_PATTERN.should match("SIP/2.0 100 Trying")
    end

    it "matches status lines without a reason phrase" do
      RSIP::Grammar::SIPGrammar::STATUS_LINE_PATTERN.should match("SIP/2.0 200")
    end

    it "matches status lines with trailing CRLF" do
      RSIP::Grammar::SIPGrammar::STATUS_LINE_PATTERN.should match("SIP/2.0 200 OK\r\n")
    end

    it "rejects lines missing SIP-Version" do
      RSIP::Grammar::SIPGrammar::STATUS_LINE_PATTERN.should_not match("200 OK")
    end

    it "rejects lines with non-numeric status code" do
      RSIP::Grammar::SIPGrammar::STATUS_LINE_PATTERN.should_not match("SIP/2.0 abc OK")
    end
  end

  # --- Compact Header Map ---
  describe "COMPACT_HEADER_MAP" do
    it "maps all RFC 3261 Section 20 compact forms" do
      RSIP::Grammar::SIPGrammar::COMPACT_HEADER_MAP["c"].should == "Content-Type"
      RSIP::Grammar::SIPGrammar::COMPACT_HEADER_MAP["e"].should == "Content-Encoding"
      RSIP::Grammar::SIPGrammar::COMPACT_HEADER_MAP["f"].should == "From"
      RSIP::Grammar::SIPGrammar::COMPACT_HEADER_MAP["i"].should == "Call-ID"
      RSIP::Grammar::SIPGrammar::COMPACT_HEADER_MAP["k"].should == "Supported"
      RSIP::Grammar::SIPGrammar::COMPACT_HEADER_MAP["l"].should == "Content-Length"
      RSIP::Grammar::SIPGrammar::COMPACT_HEADER_MAP["m"].should == "Contact"
      RSIP::Grammar::SIPGrammar::COMPACT_HEADER_MAP["s"].should == "Subject"
      RSIP::Grammar::SIPGrammar::COMPACT_HEADER_MAP["t"].should == "To"
      RSIP::Grammar::SIPGrammar::COMPACT_HEADER_MAP["v"].should == "Via"
    end

    it "contains exactly 10 entries" do
      RSIP::Grammar::SIPGrammar::COMPACT_HEADER_MAP.size.should == 10
    end

    it "is frozen" do
      RSIP::Grammar::SIPGrammar::COMPACT_HEADER_MAP.should be_frozen
    end
  end
end

describe "RSIP::Grammar.validate integration" do
  describe ":sip_version" do
    it "validates SIP/2.0" do
      RSIP::Grammar.validate(:sip_version, "SIP/2.0").should be true
    end

    it "rejects lowercase sip/2.0" do
      RSIP::Grammar.validate(:sip_version, "sip/2.0").should be false
    end

    it "rejects partial version string" do
      RSIP::Grammar.validate(:sip_version, "SIP/2").should be false
    end
  end

  describe ":method (lenient)" do
    it "accepts all STANDARD_METHODS" do
      RSIP::Grammar::SIPGrammar::STANDARD_METHODS.each do |m|
        RSIP::Grammar.validate(:method, m).should be true
      end
    end

    it "accepts extension methods" do
      RSIP::Grammar.validate(:method, "CUSTOM").should be true
    end
  end

  describe ":method_strict" do
    it "accepts INVITE" do
      RSIP::Grammar.validate(:method_strict, "INVITE").should be true
    end

    it "rejects unknown extension method" do
      RSIP::Grammar.validate(:method_strict, "FOOBAR").should be false
    end
  end

  describe ":status_code" do
    it "accepts 3-digit codes" do
      RSIP::Grammar.validate(:status_code, "200").should be true
      RSIP::Grammar.validate(:status_code, "404").should be true
      RSIP::Grammar.validate(:status_code, "603").should be true
    end

    it "rejects non 3-digit codes" do
      RSIP::Grammar.validate(:status_code, "99").should be false
      RSIP::Grammar.validate(:status_code, "1000").should be false
      RSIP::Grammar.validate(:status_code, "abc").should be false
    end
  end

  describe ":field_name" do
    it "accepts standard header names" do
      RSIP::Grammar.validate(:field_name, "Via").should be true
      RSIP::Grammar.validate(:field_name, "Content-Type").should be true
    end

    it "accepts compact single-character header names" do
      RSIP::Grammar.validate(:field_name, "v").should be true
      RSIP::Grammar.validate(:field_name, "f").should be true
    end
  end

  describe ":request_line" do
    it "validates a standard INVITE request line" do
      RSIP::Grammar.validate(:request_line, "INVITE sip:user@example.com SIP/2.0").should be true
    end

    it "rejects malformed request lines" do
      RSIP::Grammar.validate(:request_line, "INVITE SIP/2.0").should be false
    end
  end

  describe ":status_line" do
    it "validates a standard 200 OK response line" do
      RSIP::Grammar.validate(:status_line, "SIP/2.0 200 OK").should be true
    end

    it "rejects malformed status lines" do
      RSIP::Grammar.validate(:status_line, "200 OK").should be false
    end
  end
end
