require "spec_helper"

include RSIP::Message

describe "New and fixed RFC 3261 header classes" do
  # ===== SupportedHeader via standard form =====
  describe "SupportedHeader (standard form)" do
    it "should parse from standard header name 'Supported'" do
      header = Header.parse_line("Supported: timer")
      header.should be_an_instance_of Header::SupportedHeader
    end

    it "should return 'Supported' for default_name when parsed from standard form" do
      header = Header.parse_line("Supported: timer")
      header.default_name.should == "Supported"
    end

    it "should return 'k' for compact_name when parsed from standard form" do
      header = Header.parse_line("Supported: timer")
      header.compact_name.should == "k"
    end

    it "should lazy-parse Supported header token list from standard form" do
      header = Header.parse_line("Supported: timer, replaces, 100rel")
      parsed = header.parsed_value
      parsed.should be_an_instance_of Header::ParsedValue
      parsed.object.should == %w(timer replaces 100rel)
    end

    it "should lazy-parse single Supported token from standard form" do
      header = Header.parse_line("Supported: timer")
      parsed = header.parsed_value
      parsed.object.should == %w(timer)
    end

    it "should be accessible from INVITE fixture via headers_by_key" do
      msg = Message.parse(INVITE)
      supported = msg.headers_by_key("supported")
      supported.should_not be_empty
      supported.first.should be_an_instance_of Header::SupportedHeader
    end
  end

  # ===== SubjectHeader via standard form =====
  describe "SubjectHeader (standard form)" do
    it "should parse from standard header name 'Subject'" do
      header = Header.parse_line("Subject: Meeting reminder")
      header.should be_an_instance_of Header::SubjectHeader
    end

    it "should return 'Subject' for default_name" do
      header = Header.parse_line("Subject: test")
      header.default_name.should == "Subject"
    end

    it "should return 's' for compact_name" do
      header = Header.parse_line("Subject: test")
      header.compact_name.should == "s"
    end

    it "should parse from compact header name 's'" do
      header = Header.parse_line("s: Meeting reminder")
      header.should be_an_instance_of Header::SubjectHeader
    end

    it "should preserve subject value" do
      header = Header.parse_line("Subject: Tech Support")
      header.value.should match(/Tech Support/)
    end

    it "should handle empty Subject value" do
      header = Header.parse_line("Subject: ")
      header.should be_an_instance_of Header::SubjectHeader
    end
  end

  # ===== MinExpiresHeader =====
  describe 'MinExpiresHeader' do
    it "should parse from standard header name 'Min-Expires'" do
      header = Header.parse_line('Min-Expires: 60')
      header.should be_an_instance_of Header::MinExpiresHeader
    end

    it "should return 'Min-Expires' for default_name" do
      header = Header.parse_line('Min-Expires: 60')
      header.default_name.should == 'Min-Expires'
    end

    it 'should lazy-parse Min-Expires as integer seconds' do
      header = Header.parse_line('Min-Expires: 60')
      parsed = header.parsed_value
      parsed.should be_an_instance_of Header::ParsedValue
      parsed.object.should == 60
    end

    it 'should lazy-parse large Min-Expires value' do
      header = Header.parse_line('Min-Expires: 3600')
      parsed = header.parsed_value
      parsed.object.should == 3600
    end

    it 'should lazy-parse Min-Expires: 0' do
      header = Header.parse_line('Min-Expires: 0')
      parsed = header.parsed_value
      parsed.object.should == 0
    end
  end

  # ===== ContentEncodingHeader =====
  describe 'ContentEncodingHeader' do
    it "should parse from standard header name 'Content-Encoding'" do
      header = Header.parse_line('Content-Encoding: gzip')
      header.should be_an_instance_of Header::ContentEncodingHeader
    end

    it "should parse from compact header name 'e'" do
      header = Header.parse_line('e: gzip')
      header.should be_an_instance_of Header::ContentEncodingHeader
    end

    it "should return 'Content-Encoding' for default_name" do
      header = Header.parse_line('Content-Encoding: gzip')
      header.default_name.should == 'Content-Encoding'
    end

    it "should return 'e' for compact_name" do
      header = Header.parse_line('Content-Encoding: gzip')
      header.compact_name.should == 'e'
    end

    it 'should lazy-parse Content-Encoding as token array' do
      header = Header.parse_line('Content-Encoding: gzip')
      parsed = header.parsed_value
      parsed.should be_an_instance_of Header::ParsedValue
      parsed.object.should == %w(gzip)
    end

    it 'should lazy-parse multiple comma-separated encodings' do
      header = Header.parse_line('Content-Encoding: gzip, deflate')
      parsed = header.parsed_value
      parsed.object.should == %w(gzip deflate)
    end

    it 'should serialize compact e header preserving key' do
      header = Header.parse_line('e: gzip')
      serialized = header.serialize
      serialized.should include('e:')
    end
  end

  # ===== ReplyToHeader =====
  describe 'ReplyToHeader' do
    it "should parse from standard header name 'Reply-To'" do
      header = Header.parse_line('Reply-To: <sip:user@example.com>')
      header.should be_an_instance_of Header::ReplyToHeader
    end

    it "should return 'Reply-To' for default_name" do
      header = Header.parse_line('Reply-To: <sip:user@example.com>')
      header.default_name.should == 'Reply-To'
    end

    it 'should lazy-parse Reply-To as address of record' do
      header = Header.parse_line('Reply-To: <sip:admin@example.com>')
      parsed = header.parsed_value
      parsed.should be_an_instance_of Header::ParsedValue
    end

    it 'should preserve Reply-To with display name' do
      header = Header.parse_line('Reply-To: "Support" <sip:support@example.com>')
      header.value.should match(/Support/)
    end
  end

  # ===== RetryAfterHeader =====
  describe 'RetryAfterHeader' do
    it "should parse from standard header name 'Retry-After'" do
      header = Header.parse_line('Retry-After: 120')
      header.should be_an_instance_of Header::RetryAfterHeader
    end

    it "should return 'Retry-After' for default_name" do
      header = Header.parse_line('Retry-After: 120')
      header.default_name.should == 'Retry-After'
    end

    it 'should lazy-parse Retry-After as integer seconds' do
      header = Header.parse_line('Retry-After: 120')
      parsed = header.parsed_value
      parsed.should be_an_instance_of Header::ParsedValue
      parsed.object.should == 120
    end

    it 'should lazy-parse Retry-After: 0' do
      header = Header.parse_line('Retry-After: 0')
      parsed = header.parsed_value
      parsed.object.should == 0
    end
  end

  # ===== WWWAuthenticateHeader =====
  describe 'WWWAuthenticateHeader' do
    it "should parse from standard header name 'WWW-Authenticate'" do
      header = Header.parse_line('WWW-Authenticate: Digest realm="example.com", nonce="abc123"')
      header.should be_an_instance_of Header::WWWAuthenticateHeader
    end

    it "should return 'WWW-Authenticate' for default_name" do
      header = Header.parse_line('WWW-Authenticate: Digest realm="example.com"')
      header.default_name.should == 'WWW-Authenticate'
    end

    it 'should preserve WWW-Authenticate value' do
      header = Header.parse_line('WWW-Authenticate: Digest realm="example.com", nonce="abc123", algorithm=MD5')
      header.value.should match(/Digest/)
      header.value.should match(/realm/)
      header.value.should match(/nonce/)
    end
  end

  # ===== AuthorizationHeader =====
  describe 'AuthorizationHeader' do
    it "should parse from standard header name 'Authorization'" do
      header = Header.parse_line('Authorization: Digest username="alice", realm="example.com"')
      header.should be_an_instance_of Header::AuthorizationHeader
    end

    it "should return 'Authorization' for default_name" do
      header = Header.parse_line('Authorization: Digest username="alice"')
      header.default_name.should == 'Authorization'
    end

    it 'should preserve Authorization value' do
      header = Header.parse_line('Authorization: Digest username="alice", realm="example.com", nonce="abc", response="xyz"')
      header.value.should match(/Digest/)
      header.value.should match(/username/)
    end
  end

  # ===== ProxyAuthenticateHeader =====
  describe 'ProxyAuthenticateHeader' do
    it "should parse from standard header name 'Proxy-Authenticate'" do
      header = Header.parse_line('Proxy-Authenticate: Digest realm="proxy.example.com"')
      header.should be_an_instance_of Header::ProxyAuthenticateHeader
    end

    it "should return 'Proxy-Authenticate' for default_name" do
      header = Header.parse_line('Proxy-Authenticate: Digest realm="proxy.example.com"')
      header.default_name.should == 'Proxy-Authenticate'
    end

    it 'should preserve Proxy-Authenticate value' do
      header = Header.parse_line('Proxy-Authenticate: Digest realm="proxy.example.com", nonce="xyz"')
      header.value.should match(/Digest/)
      header.value.should match(/realm/)
    end
  end

  # ===== ProxyAuthorizationHeader =====
  describe 'ProxyAuthorizationHeader' do
    it "should parse from standard header name 'Proxy-Authorization'" do
      header = Header.parse_line('Proxy-Authorization: Digest username="bob", realm="proxy.example.com"')
      header.should be_an_instance_of Header::ProxyAuthorizationHeader
    end

    it "should return 'Proxy-Authorization' for default_name" do
      header = Header.parse_line('Proxy-Authorization: Digest username="bob"')
      header.default_name.should == 'Proxy-Authorization'
    end

    it 'should preserve Proxy-Authorization value' do
      header = Header.parse_line('Proxy-Authorization: Digest username="bob", realm="proxy.example.com"')
      header.value.should match(/Digest/)
      header.value.should match(/username/)
    end
  end

  # ===== ContentEncodingHeader =====
  describe 'ContentEncodingHeader' do
    it "should parse from standard header name 'Content-Encoding'" do
      header = Header.parse_line('Content-Encoding: gzip')
      header.should be_an_instance_of Header::ContentEncodingHeader
    end

    it "should parse from compact header name 'e'" do
      header = Header.parse_line('e: gzip')
      header.should be_an_instance_of Header::ContentEncodingHeader
    end

    it "should return 'Content-Encoding' for default_name" do
      header = Header.parse_line('Content-Encoding: gzip')
      header.default_name.should == 'Content-Encoding'
    end

    it "should return 'e' for compact_name" do
      header = Header.parse_line('Content-Encoding: gzip')
      header.compact_name.should == 'e'
    end

    it 'should lazy-parse Content-Encoding token list' do
      header = Header.parse_line('Content-Encoding: gzip, deflate')
      parsed = header.parsed_value
      parsed.object.should == %w(gzip deflate)
    end
  end

  # ===== ReplyToHeader =====
  describe 'ReplyToHeader' do
    it "should parse from standard header name 'Reply-To'" do
      header = Header.parse_line('Reply-To: <sip:reply@example.com>')
      header.should be_an_instance_of Header::ReplyToHeader
    end

    it "should return 'Reply-To' for default_name" do
      header = Header.parse_line('Reply-To: <sip:reply@example.com>')
      header.default_name.should == 'Reply-To'
    end

    it 'should lazy-parse Reply-To as address of record' do
      header = Header.parse_line('Reply-To: <sip:reply@example.com>')
      parsed = header.parsed_value
      parsed.should be_an_instance_of Header::ParsedValue
    end

    it 'should handle Reply-To with display name' do
      header = Header.parse_line('Reply-To: "Reply To Me" <sip:reply@example.com>')
      header.value.should match(/Reply To Me/)
    end
  end

  # ===== RetryAfterHeader =====
  describe 'RetryAfterHeader' do
    it "should parse from standard header name 'Retry-After'" do
      header = Header.parse_line('Retry-After: 60')
      header.should be_an_instance_of Header::RetryAfterHeader
    end

    it "should return 'Retry-After' for default_name" do
      header = Header.parse_line('Retry-After: 60')
      header.default_name.should == 'Retry-After'
    end

    it 'should lazy-parse Retry-After as integer seconds' do
      header = Header.parse_line('Retry-After: 60')
      parsed = header.parsed_value
      parsed.object.should == 60
    end

    it 'should lazy-parse large Retry-After value' do
      header = Header.parse_line('Retry-After: 3600')
      parsed = header.parsed_value
      parsed.object.should == 3600
    end

    it 'should lazy-parse zero Retry-After' do
      header = Header.parse_line('Retry-After: 0')
      parsed = header.parsed_value
      parsed.object.should == 0
    end
  end

  # ===== WWWAuthenticateHeader =====
  describe 'WWWAuthenticateHeader' do
    it "should parse from standard header name 'WWW-Authenticate'" do
      header = Header.parse_line('WWW-Authenticate: Digest realm="example.com"')
      header.should be_an_instance_of Header::WWWAuthenticateHeader
    end

    it "should return 'WWW-Authenticate' for default_name" do
      header = Header.parse_line('WWW-Authenticate: Digest realm="example.com"')
      header.default_name.should == 'WWW-Authenticate'
    end

    it 'should preserve WWW-Authenticate value' do
      header = Header.parse_line('WWW-Authenticate: Digest realm="example.com", nonce="abc123"')
      header.value.should match(/Digest/)
      header.value.should match(/realm="example.com"/)
    end

    it 'should handle WWW-Authenticate with Basic auth' do
      header = Header.parse_line('WWW-Authenticate: Basic realm="example.com"')
      header.value.should match(/Basic/)
    end
  end

  # ===== AuthorizationHeader =====
  describe 'AuthorizationHeader' do
    it "should parse from standard header name 'Authorization'" do
      header = Header.parse_line('Authorization: Digest username="alice"')
      header.should be_an_instance_of Header::AuthorizationHeader
    end

    it "should return 'Authorization' for default_name" do
      header = Header.parse_line('Authorization: Digest username="alice"')
      header.default_name.should == 'Authorization'
    end

    it 'should preserve Authorization value' do
      header = Header.parse_line('Authorization: Digest username="alice", realm="example.com"')
      header.value.should match(/Digest/)
      header.value.should match(/username="alice"/)
    end

    it 'should handle Authorization with Basic auth' do
      header = Header.parse_line('Authorization: Basic dXNlcm5hbWU6cGFzc3dvcmQ=')
      header.value.should match(/Basic/)
    end
  end

  # ===== ProxyAuthenticateHeader =====
  describe 'ProxyAuthenticateHeader' do
    it "should parse from standard header name 'Proxy-Authenticate'" do
      header = Header.parse_line('Proxy-Authenticate: Digest realm="proxy.example.com"')
      header.should be_an_instance_of Header::ProxyAuthenticateHeader
    end

    it "should return 'Proxy-Authenticate' for default_name" do
      header = Header.parse_line('Proxy-Authenticate: Digest realm="proxy.example.com"')
      header.default_name.should == 'Proxy-Authenticate'
    end

    it 'should preserve Proxy-Authenticate value' do
      header = Header.parse_line('Proxy-Authenticate: Digest realm="proxy.example.com", nonce="xyz789"')
      header.value.should match(/Digest/)
      header.value.should match(/realm="proxy.example.com"/)
    end
  end

  # ===== ProxyAuthorizationHeader =====
  describe 'ProxyAuthorizationHeader' do
    it "should parse from standard header name 'Proxy-Authorization'" do
      header = Header.parse_line('Proxy-Authorization: Digest username="bob"')
      header.should be_an_instance_of Header::ProxyAuthorizationHeader
    end

    it "should return 'Proxy-Authorization' for default_name" do
      header = Header.parse_line('Proxy-Authorization: Digest username="bob"')
      header.default_name.should == 'Proxy-Authorization'
    end

    it 'should preserve Proxy-Authorization value' do
      header = Header.parse_line('Proxy-Authorization: Digest username="bob", realm="proxy.example.com"')
      header.value.should match(/Digest/)
      header.value.should match(/username="bob"/)
    end
  end

  # ===== Integration: new headers accessible via headers_by_key =====
  describe 'Integration with SIPRequest headers_by_key' do
    it 'should find Supported header via standard key after parsing message' do
      msg_text = INVITE.gsub("\r\n\r\n", "\r\nSupported: timer, 100rel\r\n\r\n")
      msg = Message.parse(msg_text)
      supported = msg.headers_by_key('supported')
      supported.should_not be_empty
      supported.first.should be_an_instance_of Header::SupportedHeader
    end

    it 'should find Supported header via compact k: after parsing message' do
      msg_text = INVITE_WITH_COMPACT_HEADERS.gsub("\r\n\r\n", "\r\nk: timer\r\n\r\n")
      msg = Message.parse(msg_text)
      supported = msg.headers_by_key('supported')
      supported.should_not be_empty
      supported.first.should be_an_instance_of Header::SupportedHeader
    end

    it 'should find Min-Expires header after parsing message' do
      msg_text = "SIP/2.0 423 Interval Too Brief\r\nVia: SIP/2.0/UDP proxy.example.com;branch=z9hG4bK423\r\nMin-Expires: 60\r\nTo: <sip:user@example.com>\r\nFrom: <sip:caller@example.com>\r\nCall-ID: abc@example.com\r\nCSeq: 1 REGISTER\r\n\r\n"
      msg = Message.parse(msg_text)
      min_exp = msg.headers_by_key('min-expires')
      min_exp.should_not be_empty
      min_exp.first.should be_an_instance_of Header::MinExpiresHeader
    end

    it 'should find Content-Encoding header via standard key' do
      msg_text = INVITE.gsub("\r\n\r\n", "\r\nContent-Encoding: gzip\r\n\r\n")
      msg = Message.parse(msg_text)
      ce = msg.headers_by_key('content-encoding')
      ce.should_not be_empty
      ce.first.should be_an_instance_of Header::ContentEncodingHeader
    end

    it 'should find Authorization header after parsing message' do
      auth_val = 'Digest username="alice", realm="example.com", nonce="abc", response="xyz"'
      msg_text = "REGISTER sip:example.com SIP/2.0\r\nVia: SIP/2.0/UDP client.example.com;branch=z9hG4bK-1\r\nMax-Forwards: 70\r\nTo: <sip:alice@example.com>\r\nFrom: <sip:alice@example.com>;tag=12345\r\nCall-ID: reg-1@example.com\r\nCSeq: 1 REGISTER\r\nContact: <sip:alice@client.example.com>\r\nAuthorization: #{auth_val}\r\nContent-Length: 0\r\n\r\n"
      msg = Message.parse(msg_text)
      auth = msg.headers_by_key('authorization')
      auth.should_not be_empty
      auth.first.should be_an_instance_of Header::AuthorizationHeader
    end

    it 'should find WWW-Authenticate header after parsing response' do
      msg_text = "SIP/2.0 401 Unauthorized\r\nVia: SIP/2.0/UDP proxy.example.com;branch=z9hG4bK401\r\nWWW-Authenticate: Digest realm=\"example.com\", nonce=\"abc123\"\r\nTo: <sip:user@example.com>\r\nFrom: <sip:caller@example.com>\r\nCall-ID: abc@example.com\r\nCSeq: 1 REGISTER\r\n\r\n"
      msg = Message.parse(msg_text)
      www_auth = msg.headers_by_key('www-authenticate')
      www_auth.should_not be_empty
      www_auth.first.should be_an_instance_of Header::WWWAuthenticateHeader
    end
  end
end
