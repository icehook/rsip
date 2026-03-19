require "spec_helper"

include RSIP::Message

describe "Missing RFC 3261 Section 20 typed header classes" do
  # ===== AlertInfoHeader =====
  describe "AlertInfoHeader" do
    let(:line) { "Alert-Info: <http://www.example.com/sounds/moo.wav>" }
    subject { Header.parse_line(line) }

    it "should parse as AlertInfoHeader, not GenericHeader" do
      subject.should be_an_instance_of Header::AlertInfoHeader
    end

    it "should not be a bare GenericHeader" do
      subject.class.should_not eq Header::GenericHeader
    end

    it "should return the raw value string" do
      subject.value.should == "<http://www.example.com/sounds/moo.wav>"
    end

    it "should return 'Alert-Info' for default_name" do
      subject.default_name.should == "Alert-Info"
    end
  end

  # ===== CallInfoHeader =====
  describe "CallInfoHeader" do
    let(:line) { "Call-Info: <http://www.example.com/alice/photo.jpg> ;purpose=icon" }
    subject { Header.parse_line(line) }

    it "should parse as CallInfoHeader, not GenericHeader" do
      subject.should be_an_instance_of Header::CallInfoHeader
    end

    it "should not be a bare GenericHeader" do
      subject.class.should_not eq Header::GenericHeader
    end

    it "should return the raw value string" do
      subject.value.should == "<http://www.example.com/alice/photo.jpg> ;purpose=icon"
    end

    it "should return 'Call-Info' for default_name" do
      subject.default_name.should == "Call-Info"
    end
  end

  # ===== ErrorInfoHeader =====
  describe "ErrorInfoHeader" do
    let(:line) { "Error-Info: <sip:not-in-service-recording@atlanta.com>" }
    subject { Header.parse_line(line) }

    it "should parse as ErrorInfoHeader, not GenericHeader" do
      subject.should be_an_instance_of Header::ErrorInfoHeader
    end

    it "should not be a bare GenericHeader" do
      subject.class.should_not eq Header::GenericHeader
    end

    it "should return the raw value string" do
      subject.value.should == "<sip:not-in-service-recording@atlanta.com>"
    end

    it "should return 'Error-Info' for default_name" do
      subject.default_name.should == "Error-Info"
    end
  end

  # ===== InReplyToHeader =====
  describe "InReplyToHeader" do
    let(:line) { "In-Reply-To: 70710@saturn.bell-tel.com, 17320@saturn.bell-tel.com" }
    subject { Header.parse_line(line) }

    it "should parse as InReplyToHeader, not GenericHeader" do
      subject.should be_an_instance_of Header::InReplyToHeader
    end

    it "should not be a bare GenericHeader" do
      subject.class.should_not eq Header::GenericHeader
    end

    it "should return the raw value string" do
      subject.value.should == "70710@saturn.bell-tel.com, 17320@saturn.bell-tel.com"
    end

    it "should return 'In-Reply-To' for default_name" do
      subject.default_name.should == "In-Reply-To"
    end
  end

  # ===== MIMEVersionHeader =====
  describe "MIMEVersionHeader" do
    let(:line) { "MIME-Version: 1.0" }
    subject { Header.parse_line(line) }

    it "should parse as MIMEVersionHeader, not GenericHeader" do
      subject.should be_an_instance_of Header::MIMEVersionHeader
    end

    it "should not be a bare GenericHeader" do
      subject.class.should_not eq Header::GenericHeader
    end

    it "should return the raw value string" do
      subject.value.should == "1.0"
    end

    it "should return 'MIME-Version' for default_name" do
      subject.default_name.should == "MIME-Version"
    end
  end

  # ===== OrganizationHeader =====
  describe "OrganizationHeader" do
    let(:line) { "Organization: Boxes by Bob" }
    subject { Header.parse_line(line) }

    it "should parse as OrganizationHeader, not GenericHeader" do
      subject.should be_an_instance_of Header::OrganizationHeader
    end

    it "should not be a bare GenericHeader" do
      subject.class.should_not eq Header::GenericHeader
    end

    it "should return the raw value string" do
      subject.value.should == "Boxes by Bob"
    end

    it "should return 'Organization' for default_name" do
      subject.default_name.should == "Organization"
    end
  end

  # ===== PriorityHeader =====
  describe "PriorityHeader" do
    let(:line) { "Priority: urgent" }
    subject { Header.parse_line(line) }

    it "should parse as PriorityHeader, not GenericHeader" do
      subject.should be_an_instance_of Header::PriorityHeader
    end

    it "should not be a bare GenericHeader" do
      subject.class.should_not eq Header::GenericHeader
    end

    it "should return the raw value string" do
      subject.value.should == "urgent"
    end

    it "should return 'Priority' for default_name" do
      subject.default_name.should == "Priority"
    end
  end

  # ===== TimestampHeader =====
  describe "TimestampHeader" do
    let(:line) { "Timestamp: 54" }
    subject { Header.parse_line(line) }

    it "should parse as TimestampHeader, not GenericHeader" do
      subject.should be_an_instance_of Header::TimestampHeader
    end

    it "should not be a bare GenericHeader" do
      subject.class.should_not eq Header::GenericHeader
    end

    it "should return the raw value string" do
      subject.value.should == "54"
    end

    it "should return 'Timestamp' for default_name" do
      subject.default_name.should == "Timestamp"
    end
  end

  # ===== AuthenticationInfoHeader =====
  describe "AuthenticationInfoHeader" do
    let(:line) { "Authentication-Info: nextnonce=\"47364c23432d2e131a5fb210812c\"" }
    subject { Header.parse_line(line) }

    it "should parse as AuthenticationInfoHeader, not GenericHeader" do
      subject.should be_an_instance_of Header::AuthenticationInfoHeader
    end

    it "should not be a bare GenericHeader" do
      subject.class.should_not eq Header::GenericHeader
    end

    it "should return the raw value string" do
      subject.value.should == "nextnonce=\"47364c23432d2e131a5fb210812c\""
    end

    it "should return 'Authentication-Info' for default_name" do
      subject.default_name.should == "Authentication-Info"
    end

    it "should wrap value via parsed_value" do
      subject.parsed_value.should be_an_instance_of Header::ParsedValue
    end
  end

  # ===== ContentDispositionHeader =====
  describe "ContentDispositionHeader" do
    let(:line) { "Content-Disposition: session" }
    subject { Header.parse_line(line) }

    it "should parse as ContentDispositionHeader, not GenericHeader" do
      subject.should be_an_instance_of Header::ContentDispositionHeader
    end

    it "should not be a bare GenericHeader" do
      subject.class.should_not eq Header::GenericHeader
    end

    it "should return the raw value string" do
      subject.value.should == "session"
    end

    it "should return 'Content-Disposition' for default_name" do
      subject.default_name.should == "Content-Disposition"
    end

    it "should wrap value via parsed_value" do
      subject.parsed_value.should be_an_instance_of Header::ParsedValue
    end
  end

  # ===== ContentLanguageHeader =====
  describe "ContentLanguageHeader" do
    let(:line) { "Content-Language: en" }
    subject { Header.parse_line(line) }

    it "should parse as ContentLanguageHeader, not GenericHeader" do
      subject.should be_an_instance_of Header::ContentLanguageHeader
    end

    it "should not be a bare GenericHeader" do
      subject.class.should_not eq Header::GenericHeader
    end

    it "should return the raw value string" do
      subject.value.should == "en"
    end

    it "should return 'Content-Language' for default_name" do
      subject.default_name.should == "Content-Language"
    end

    it "should wrap value via parsed_value" do
      subject.parsed_value.should be_an_instance_of Header::ParsedValue
    end
  end
end
