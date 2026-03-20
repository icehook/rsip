require "spec_helper"
require "yaml"

include RSIP::Message

describe "SIPIT Torture Test Messages" do
  FIXTURE_DIR = File.expand_path("../../../support/sipit", __dir__).freeze
  MANIFEST_PATH = File.join(FIXTURE_DIR, "fixture_manifest.yml").freeze
  MANIFEST = YAML.load_file(MANIFEST_PATH).freeze
  FIXTURE_FILES = Dir.glob(File.join(FIXTURE_DIR, "test*.txt")).sort.freeze

  def fixture_path(file_name)
    File.join(FIXTURE_DIR, file_name)
  end

  def fixture(file_name)
    File.binread(fixture_path(file_name))
  end

  it "provides all 42 SIPIT fixtures" do
    FIXTURE_FILES.size.should == 42
  end

  describe "legal message fixtures" do
    MANIFEST.fetch("legal").each do |file_name|
      it "parses #{file_name}" do
        parsed = Message.parse(fixture(file_name))
        parsed.should_not be_nil
        parsed.should be_a(RSIP::Message::SIPRequest)
      end
    end
  end

  describe "all fixtures are handled safely" do
    FIXTURE_FILES.each do |file_path|
      file_name = File.basename(file_path)

      it "handles #{file_name} without unexpected exceptions" do
        begin
          parsed = Message.parse(fixture(file_name))
          parsed.should be_a(RSIP::Message::SIPRequest).or be_a(RSIP::Message::SIPResponse)
        rescue SIPError, SIPParserError, RFCABNFError
          true.should == true
        end
      end
    end
  end

  describe "strict mode behavior" do
    it "rejects unknown method fixture" do
      -> { Message.parse(fixture(MANIFEST.fetch("strict").fetch("unknown_method")), :strict => true) }.should raise_error(SIPError)
    end

    it "rejects cseq method mismatch fixture" do
      -> { Message.parse(fixture(MANIFEST.fetch("strict").fetch("cseq_mismatch")), :strict => true) }.should raise_error(SIPError)
    end

    it "rejects fixture with missing required headers under strict grammar validation" do
      -> { Message.parse(fixture(MANIFEST.fetch("strict").fetch("missing_required_headers")), :strict => true, :validate_grammar => true) }.should raise_error(SIPError)
    end

    it "rejects fixture with leading-zero SIP version under strict grammar validation" do
      -> { Message.parse(fixture(MANIFEST.fetch("strict").fetch("leading_zero_sip_version")), :strict => true, :validate_grammar => true) }.should raise_error(RFCABNFError)
    end

    it "rejects fixture with unsupported SIP version under strict grammar validation" do
      -> { Message.parse(fixture(MANIFEST.fetch("strict").fetch("unsupported_sip_version")), :strict => true, :validate_grammar => true) }.should raise_error(RFCABNFError)
    end
  end

  describe "spot checks on parsed content" do
    it "retains escaped request-uri details in escaped-request-uri fixture" do
      parsed = Message.parse(fixture(MANIFEST.fetch("spot_checks").fetch("escaped_request_uri")))
      parsed.method.should == "INVITE"
      parsed.data.should include("sip%3Auser%40example.com")
    end

    it "keeps Max-Forwards zero in zero-max-forwards fixture" do
      parsed = Message.parse(fixture(MANIFEST.fetch("spot_checks").fetch("zero_max_forwards")))
      parsed.headers_by_key("max-forwards").first.value.strip.should == "0"
    end
  end
end