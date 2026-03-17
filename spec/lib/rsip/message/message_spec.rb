require 'spec_helper'

include RSIP::Message

describe RSIP::Message do
  it 'should throw SIPError when message type not found' do
    -> { Message.parse('testing') }.should raise_error(SIPError)
  end

  it 'should parse an INVITE and return a SIPRequest instance' do
    Message.parse(INVITE).should be_an_instance_of SIPRequest
  end

  it 'should parse a REDIRECT and return a SIPResponse instance' do
    Message.parse(REDIRECT).should be_an_instance_of SIPResponse
  end

  it 'should parse a INVITE_WITH_COMPACT_HEADERS and return a SIPRequest instance' do
    Message.parse(INVITE_WITH_COMPACT_HEADERS).should be_an_instance_of SIPRequest
  end

  it 'should parse a INVITE_WITH_COMPACT_HEADERS and set headers to format=compact' do
    sr = Message.parse(INVITE_WITH_COMPACT_HEADERS)
    to_header = sr.headers_by_key('to')[0]
    to_header.serialize[0].should == 't'
  end

  it "parses request contract: method and request_uri from INVITE" do
    request = Message.parse(INVITE)

    request.should be_an_instance_of SIPRequest
    request.method.should == 'INVITE'
    request.request_uri.should be_an_instance_of SIPURI
  end

  it "parses response contract: status_code and reason from REDIRECT" do
    response = Message.parse(REDIRECT)

    response.should be_an_instance_of SIPResponse
    response.status_code.should == 300
    response.reason.should == 'Redirect'
  end

  it "preserves CRLF framing between header and body sections" do
    INVITE.should include("\r\n\r\n")
    lambda { Message.parse(INVITE) }.should_not raise_error
  end

  it "maps compact headers to canonical keys for lookup" do
    request = Message.parse(INVITE_WITH_COMPACT_HEADERS)

    request.headers_by_key('to').should_not be_empty
    request.headers_by_key('from').should_not be_empty
    request.headers_by_key('via').should_not be_empty
    request.headers_by_key('contact').should_not be_empty
    request.headers_by_key('call-id').should_not be_empty
    request.headers_by_key('content-type').should_not be_empty
    request.headers_by_key('content-length').should_not be_empty
  end

  it "supports strict mode at top-level parse" do
    Message.parse(INVITE, :strict => true).should be_an_instance_of SIPRequest
  end

  it "rejects unknown method in strict mode" do
    lambda { Message.parse("FOOBAR sip:user@example.com SIP/2.0\r\n\r\n", :strict => true) }.should raise_error(SIPError)
  end

  it "rejects invalid response status in strict mode" do
    lambda { Message.parse("SIP/2.0 799 NotAStatus\r\n\r\n", :strict => true) }.should raise_error(SIPError)
  end

  it "enforces Content-Length in strict mode" do
    payload = "v=0\r\n"
    msg = "INVITE sip:user@example.com SIP/2.0\r\nContent-Length: #{payload.bytesize}\r\n\r\n#{payload}"

    Message.parse(msg, :strict => true).should be_an_instance_of SIPRequest
  end

  it "rejects Content-Length mismatch in strict mode" do
    msg = "INVITE sip:user@example.com SIP/2.0\r\nContent-Length: 100\r\n\r\nshortbody"

    lambda { Message.parse(msg, :strict => true) }.should raise_error(SIPError)
  end

  it "rejects CSeq method mismatch in strict mode" do
    msg = "INVITE sip:user@example.com SIP/2.0\r\nCSeq: 1 BYE\r\nContent-Length: 0\r\n\r\n"

    lambda { Message.parse(msg, :strict => true) }.should raise_error(SIPError)
  end
end
