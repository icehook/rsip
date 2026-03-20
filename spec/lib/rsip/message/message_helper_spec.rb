require 'spec_helper'

include RSIP::Message

describe RSIP::Message::MessageHelper do
  describe '.build_message' do
    let(:request) do
      MessageHelper.build_message(
        'sip:bob@example.com',
        :body => 'hello world',
        :from => '<sip:alice@example.com>;tag=a1',
        :to => '<sip:bob@example.com>',
        :call_id => 'msg-123@example.com',
        :cseq => 42,
        :via => 'SIP/2.0/UDP 192.0.2.10:5060;branch=z9hG4bK-msg1'
      )
    end

    it 'returns a SIPRequest' do
      request.should be_an_instance_of(SIPRequest)
    end

    it 'builds a MESSAGE request' do
      request.method.should == 'MESSAGE'
      request.message?.should == true
    end

    it 'defaults Content-Type to text/plain when not provided' do
      ct = request.headers_by_key('content-type').first
      ct.should_not be_nil
      ct.value.should == 'text/plain'
    end

    it 'sets Content-Length to body bytesize' do
      cl = request.headers_by_key('content-length').first
      cl.should_not be_nil
      cl.value.to_i.should == 'hello world'.bytesize
    end

    it 'round-trips through serialization and parse' do
      parsed = Message.parse(request.to_sip_string)

      parsed.should be_an_instance_of(SIPRequest)
      parsed.method.should == 'MESSAGE'
      parsed.body.should == 'hello world'
      parsed.headers_by_key('content-type').first.value.should == 'text/plain'
    end

    it 'keeps explicit Content-Type when provided' do
      explicit = MessageHelper.build_message(
        'sip:bob@example.com',
        :body => '{"msg":"hi"}',
        :from => '<sip:alice@example.com>;tag=a1',
        :to => '<sip:bob@example.com>',
        :call_id => 'msg-124@example.com',
        :cseq => 43,
        :content_type => 'application/json'
      )

      explicit.headers_by_key('content-type').first.value.should == 'application/json'
    end
  end
end
