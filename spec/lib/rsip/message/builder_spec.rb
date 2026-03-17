require 'spec_helper'

include RSIP::Message

describe 'SIP Message Builder and Parser Extensions' do
  # ===== SIPRequest.build =====
  describe 'SIPRequest.build' do
    it 'builds a SIPRequest from method, uri string, and version' do
      req = SIPRequest.build('INVITE', 'sip:user@example.com')
      req.should be_an_instance_of SIPRequest
      req.method.should == 'INVITE'
    end

    it 'builds a SIPRequest with a SIPURI object as the URI' do
      uri = Parser.parse_uri('sip:alice@atlanta.com')
      req = SIPRequest.build('BYE', uri)
      req.should be_an_instance_of SIPRequest
      req.request_uri.host.should == 'atlanta.com'
    end

    it 'builds a SIPRequest with headers' do
      to_header = Header::ToHeader.new('To', '<sip:user@example.com>')
      from_header = Header::FromHeader.new('From', '<sip:caller@example.com>;tag=abc')
      req = SIPRequest.build('INVITE', 'sip:user@example.com', '2.0', [to_header, from_header])
      req.should be_an_instance_of SIPRequest
      req.headers_by_key('to').length.should == 1
      req.headers_by_key('from').length.should == 1
    end

    it 'builds a SIPRequest with a body' do
      body = "v=0\r\no=user 1 1 IN IP4 127.0.0.1\r\n"
      req = SIPRequest.build('INVITE', 'sip:user@example.com', '2.0', [], body)
      req.should be_an_instance_of SIPRequest
      req.body.should == body
    end

    it 'produces serialized data that can be re-parsed' do
      to_header = Header::ToHeader.new('To', '<sip:user@example.com>')
      req = SIPRequest.build('REGISTER', 'sip:example.com', '2.0', [to_header])
      reparsed = Message.parse(req.serialize)
      reparsed.should be_an_instance_of SIPRequest
      reparsed.method.should == 'REGISTER'
    end

    it 'uses the default version 2.0 when version is omitted' do
      req = SIPRequest.build('OPTIONS', 'sip:example.com')
      req.serialize.should include('SIP/2.0')
    end
  end

  # ===== SIPRequest#body =====
  describe 'SIPRequest#body' do
    it 'returns the message body from a parsed INVITE' do
      req = Message.parse(INVITE)
      b = req.body
      b.should_not be_nil
      b.should include('v=0')
    end

    it 'returns nil or empty string when no body is present' do
      msg = "INVITE sip:user@example.com SIP/2.0\r\nTo: <sip:user@example.com>\r\n\r\n"
      req = Message.parse(msg)
      result = req.body
      (result.nil? || result.empty?).should be true
    end
  end

  # ===== SIPRequest#serialize and #to_s =====
  describe 'SIPRequest#serialize and #to_s' do
    it 'returns the raw SIP message string from serialize' do
      req = Message.parse(INVITE)
      s = req.serialize
      s.should be_a String
      s.should include('INVITE')
      s.should include('SIP/2.0')
    end

    it 'returns the raw SIP message string from to_s' do
      req = Message.parse(INVITE)
      req.to_s.should == req.serialize
    end

    it 'preserves headers and body in serialized output' do
      req = Message.parse(INVITE)
      s = req.serialize
      s.should include('Call-ID:')
      s.should include('v=0')
    end
  end

  # ===== SIPResponse#body =====
  describe 'SIPResponse#body' do
    it 'returns nil or empty string when response has no body' do
      resp = Message.parse(REDIRECT)
      result = resp.body
      (result.nil? || result.empty?).should be true
    end

    it 'returns body when response has one' do
      body = "v=0\r\no=server 1 1 IN IP4 192.0.2.1\r\n"
      raw = "SIP/2.0 200 OK\r\nContent-Length: #{body.bytesize}\r\n\r\n#{body}"
      resp = Message.parse(raw)
      resp.body.should == body
    end
  end

  # ===== SIPResponse#serialize and #to_s =====
  describe 'SIPResponse#serialize and #to_s' do
    it 'returns the raw SIP message string from serialize' do
      resp = Message.parse(REDIRECT)
      s = resp.serialize
      s.should be_a String
      s.should include('SIP/2.0')
      s.should include('300')
    end

    it 'returns the raw SIP message string from to_s' do
      resp = Message.parse(REDIRECT)
      resp.to_s.should == resp.serialize
    end

    it 'serialize returns the data built by SIPResponse.build' do
      req = Message.parse(INVITE)
      resp = req.build_sip_response(200)
      s = resp.serialize
      s.should include('SIP/2.0 200 OK')
    end
  end

  # ===== SIPResponse#sip_uris_by_key =====
  describe 'SIPResponse#sip_uris_by_key' do
    it 'returns an array of SIPURIs from the Contact header of a redirect response' do
      uris = Message.parse(REDIRECT).sip_uris_by_key('contact')
      uris.should be_an_instance_of Array
      uris.first.should be_an_instance_of SIPURI
    end

    it 'returns an array of SIPURIs from the To header' do
      uris = Message.parse(REDIRECT).sip_uris_by_key('to')
      uris.should_not be_empty
      uris.first.should be_an_instance_of SIPURI
    end

    it 'returns an empty array for a key with no headers' do
      resp = Message.parse(REDIRECT)
      resp.sip_uris_by_key('record-route').should == []
    end
  end
end
