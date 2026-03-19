require 'spec_helper'

include RSIP::Message

OPTIONS_REQUEST = [
  "OPTIONS sip:carol@chicago.com SIP/2.0",
  "Via: SIP/2.0/UDP pc33.atlanta.com;branch=z9hG4bK776asdhds",
  "Max-Forwards: 70",
  "To: <sip:carol@chicago.com>",
  "From: Alice <sip:alice@atlanta.com>;tag=1928301774",
  "Call-ID: a84b4c76e66710@pc33.atlanta.com",
  "CSeq: 63104 OPTIONS",
  "Contact: <sip:alice@pc33.atlanta.com>",
  "Accept: application/sdp",
  "Content-Length: 0",
  "",
  ""
].join("\r\n")

describe RSIP::Message::OptionsHandler do
  let(:options_request) { Message.parse(OPTIONS_REQUEST) }

  describe ".build_response" do
    let(:response) { OptionsHandler.build_response(options_request) }

    it "returns a SIPResponse" do
      response.should be_an_instance_of(SIPResponse)
    end

    it "has status code 200" do
      response.status_code.should == 200
    end

    it "has reason OK" do
      response.reason.should == "OK"
    end

    it "includes Allow header with default methods" do
      allow_headers = response.headers_by_key("allow")
      allow_headers.should_not be_empty
      allow_value = allow_headers.first.value
      RSIP::Message::OptionsHandler::DEFAULT_ALLOW_METHODS.each do |method|
        allow_value.should include(method)
      end
    end

    it "includes Accept header" do
      accept_headers = response.headers_by_key("accept")
      accept_headers.should_not be_empty
      accept_headers.first.value.should include("application/sdp")
    end

    it "includes Accept-Encoding header" do
      response.headers_by_key("accept-encoding").should_not be_empty
    end

    it "includes Accept-Language header" do
      response.headers_by_key("accept-language").should_not be_empty
    end

    it "copies Via header from request" do
      response.headers_by_key("via").should_not be_empty
    end

    it "copies From header from request" do
      response.headers_by_key("from").should_not be_empty
    end

    it "copies To header from request" do
      response.headers_by_key("to").should_not be_empty
    end

    it "copies Call-ID header from request" do
      response.headers_by_key("call-id").should_not be_empty
    end

    it "copies CSeq header from request" do
      response.headers_by_key("cseq").should_not be_empty
    end

    it "omits Contact header when not provided in capabilities" do
      response.headers_by_key("contact").should be_empty
    end

    it "omits Supported header when supported list is empty" do
      response.headers_by_key("supported").should be_empty
    end
  end

  describe ".build_response with custom capabilities" do
    let(:custom_methods) { %w[INVITE BYE OPTIONS] }
    let(:custom_accept) { ["application/sdp", "text/plain"] }
    let(:response) do
      OptionsHandler.build_response(options_request, capabilities: {
        :allow => custom_methods,
        :accept => custom_accept,
        :accept_encoding => ["gzip"],
        :accept_language => ["fr"],
        :supported => ["replaces"],
        :contact => "<sip:server@example.com>"
      })
    end

    it "uses custom Allow methods" do
      allow_value = response.headers_by_key("allow").first.value
      allow_value.should == "INVITE, BYE, OPTIONS"
    end

    it "uses custom Accept types" do
      accept_value = response.headers_by_key("accept").first.value
      accept_value.should include("text/plain")
    end

    it "uses custom Accept-Encoding" do
      response.headers_by_key("accept-encoding").first.value.should == "gzip"
    end

    it "uses custom Accept-Language" do
      response.headers_by_key("accept-language").first.value.should == "fr"
    end

    it "includes Supported header when supported list is non-empty" do
      response.headers_by_key("supported").first.value.should == "replaces"
    end

    it "includes Contact header when provided" do
      response.headers_by_key("contact").should_not be_empty
      response.headers_by_key("contact").first.value.should == "<sip:server@example.com>"
    end
  end

  describe ".build_response with string-keyed capabilities" do
    it "accepts string-keyed capabilities via indifferent access" do
      response = OptionsHandler.build_response(options_request, capabilities: {
        "allow" => %w[INVITE BYE]
      })
      response.headers_by_key("allow").first.value.should == "INVITE, BYE"
    end
  end
end
