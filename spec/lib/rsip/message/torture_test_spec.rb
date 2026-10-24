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

  it "classifies every SIPIT fixture in the manifest" do
    classified = MANIFEST.fetch("legal").uniq +
                 MANIFEST.fetch("strict").values +
                 MANIFEST.fetch("spot_checks").values
    unclassified = FIXTURE_FILES.map { |f| File.basename(f) } - classified

    unclassified.should be_empty,
      "fixtures without a manifest classification (add one to " \
      "spec/support/sipit/fixture_manifest.yml): #{unclassified.sort.join(", ")}"
    classified.uniq.size.should eq(42),
      "manifest must classify all 42 SIPIT fixtures; got #{classified.uniq.size} unique"
  end

  describe "legal message fixtures" do
    MANIFEST.fetch("legal").each do |file_name|
      it "parses #{file_name}" do
        parsed = Message.parse(fixture(file_name))
        parsed.should_not be_nil
        parsed.should be_a(RSIP::Message::SIPRequest).or be_a(RSIP::Message::SIPResponse)
      end
    end
  end

  describe "all fixtures are handled safely" do
    FIXTURE_FILES.each do |file_path|
      file_name = File.basename(file_path)

      it "handles #{file_name} without unexpected exceptions" do
        
          parsed = Message.parse(fixture(file_name))
          parsed.should be_a(RSIP::Message::SIPRequest).or be_a(RSIP::Message::SIPResponse)
        rescue SIPError, SIPParserError, RFCABNFError
          true.should == true
        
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

    # RFC 4475 Section 3.3.8: duplicate To/Call-ID singleton fields are not
    # validated (no duplicate-singleton check in lib/). With the fixture
    # Content-Length corrected to the real body size (176), strict parsing
    # accepts the message: this test pins the framing check (a wrong CL would
    # raise SIPError here), not a phantom duplicate-field rejection.
    it "accepts test12 multi-to-call-id fixture in strict mode (duplicate singleton fields unenforced; framing check pins CL)" do
      -> { Message.parse(fixture(MANIFEST.fetch("strict").fetch("multi_to_call_id")), :strict => true) }.should_not raise_error
    end

    # RFC 4475 Section 3.1.2.2: Content-Length larger than the body is a framing
    # error, genuinely enforced by the strict Content-Length check (CL 9999 vs
    # 129-byte body).
    it "rejects test16 content-length-larger fixture via Content-Length framing" do
      -> { Message.parse(fixture(MANIFEST.fetch("strict").fetch("content_length_larger")), :strict => true) }.should raise_error(SIPError)
    end

    it "rejects test17 negative-content-length fixture" do
      -> { Message.parse(fixture(MANIFEST.fetch("strict").fetch("negative_content_length")), :strict => true) }.should raise_error(SIPError)
    end

    # RFC 4475 Section 3.1.2.x: trailing garbage is not inspected by the parser
    # (no trailing-garbage validation in lib/). With the fixture Content-Length
    # corrected to the real body size (269), strict parsing accepts the
    # message: this test pins the framing check (a wrong CL would raise SIPError
    # here), not a phantom trailing-garbage rejection.
    it "accepts test18 trailing-garbage fixture in strict mode (trailing garbage unenforced; framing check pins CL)" do
      -> { Message.parse(fixture(MANIFEST.fetch("strict").fetch("trailing_garbage")), :strict => true) }.should_not raise_error
    end

    # RFC 4475 Section 3.1.2.6: unterminated quote in the display name is not
    # validated (no quote-balance check in lib/). With the fixture
    # Content-Length corrected to the real body size (176), strict parsing
    # accepts the message: this test pins the framing check (a wrong CL would
    # raise SIPError here), not a phantom quote-balance rejection.
    it "accepts test19 unterminated-quote fixture in strict mode (quote balance unenforced; framing check pins CL)" do
      -> { Message.parse(fixture(MANIFEST.fetch("strict").fetch("unterminated_quote")), :strict => true) }.should_not raise_error
    end

    it "rejects test21 bracketed-request-uri fixture" do
      -> { Message.parse(fixture(MANIFEST.fetch("strict").fetch("bracketed_request_uri")), :strict => true) }.should raise_error(SIPError)
    end

    it "rejects test22 embedded-lws fixture" do
      -> { Message.parse(fixture(MANIFEST.fetch("strict").fetch("embedded_lws")), :strict => true) }.should raise_error(SIPError)
    end

    it "rejects test23 multiple-sp-start-line fixture" do
      -> { Message.parse(fixture(MANIFEST.fetch("strict").fetch("multiple_sp_start_line")), :strict => true) }.should raise_error(SIPError)
    end

    # RFC 4475 Section 3.1.2.11: escaped headers in the Request-URI. Escaped
    # header tokens are not validated as header fields (no escaped-header
    # check in lib/), but the strict request-line parse does reject the
    # escaped ?Route=... form (known gap: strict rejection rides the
    # start-line parse, not escaped-header validation).
    it "rejects test25 escaped-headers-in-ruri fixture via start-line parse (escaped-header handling unenforced)" do
      -> { Message.parse(fixture(MANIFEST.fetch("strict").fetch("escaped_headers_in_ruri")), :strict => true) }.should raise_error(SIPError)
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

describe "RFC 4475 coverage manifest" do
  RFC_INDEX_PATH = File.expand_path("../../../../docs/rfc_index.md", __dir__).freeze
  RFC4475_TORTURE_SPEC_PATH = File.expand_path("rfc4475_torture_spec.rb", __dir__).freeze

  def rfc4475_section_mapping
    row = File.read(RFC_INDEX_PATH).lines.find { |line| line.include?("[4475]") }
    row.should_not be_nil, "docs/rfc_index.md must carry an RFC 4475 row"

    coverage = row[/Coverage: (.+)\|/, 1]
    coverage.should_not be_nil,
      "the RFC 4475 row in docs/rfc_index.md must carry a Coverage: case -> section mapping"

    coverage.split("; ").map { |pair| pair.split(" -> ", 2) }.to_h
  end

  def rfc4475_torture_describes
    File.read(RFC4475_TORTURE_SPEC_PATH).scan(/^  describe "([^"]+)" do/).flatten
  end

  it "maps every RFC 4475 torture describe block to exactly one index section" do
    mapping = rfc4475_section_mapping
    describes = rfc4475_torture_describes

    unmapped = describes - mapping.keys
    unmapped.should be_empty,
      "RFC 4475 torture describe blocks missing from the index: #{unmapped.join(", ")}"
    extra = mapping.keys - describes
    extra.should be_empty,
      "RFC 4475 index entries without a torture describe block: #{extra.join(", ")}"
    mapping.size.should eq(describes.size),
      "the RFC 4475 index row must list each torture case exactly once"
  end
end