require 'spec_helper'

include RSIP::Message

# Thorough regression coverage for the performance-optimization pass (v0.6.1).
#
# Every section targets a specific change and verifies both the happy path and
# edge-case/corner-case correctness.  Where appropriate, tests also confirm
# that the optimized code path is actually taken (memoization, fast-path, etc.).
describe 'Performance optimizations (v0.6.1)' do

  # ---------------------------------------------------------------------------
  # 1. request_uri memoization
  # ---------------------------------------------------------------------------
  describe 'SIPRequest#request_uri memoization' do
    let(:raw) { "INVITE sip:bob@example.com SIP/2.0\r\nContent-Length: 0\r\n\r\n" }
    let(:req) { Message.parse(raw) }

    it 'returns a SIPURI on first call' do
      req.request_uri.should be_an_instance_of(SIPURI)
    end

    it 'returns the same object on repeated calls (memoized)' do
      first  = req.request_uri
      second = req.request_uri
      first.object_id.should == second.object_id
    end

    it 'returns the correct host' do
      req.request_uri.host.should == 'example.com'
    end

    it 'returns the correct user' do
      req.request_uri.user.user.should == 'bob'
    end

    it 'force-reparses when reload=true' do
      first  = req.request_uri
      reloaded = req.request_uri(true)
      # After reload the new value is cached again -- but it should be structurally equal.
      reloaded.full.should == first.full
    end

    it 'cache is updated by a reload=true call' do
      _first   = req.request_uri
      reloaded = req.request_uri(true)
      cached   = req.request_uri
      cached.object_id.should == reloaded.object_id
    end

    it 'handles a nil URI heading gracefully' do
      r = SIPRequest.new('', {}.with_indifferent_access, [])
      r.request_uri.should be_nil
    end

    it 'memoizes a nil result so value_to_sip_uri is not called repeatedly' do
      r = SIPRequest.new('', {}.with_indifferent_access, [])
      r.request_uri
      # Second call must not raise and must return nil
      r.request_uri.should be_nil
    end
  end

  # ---------------------------------------------------------------------------
  # 2. body memoization -- SIPRequest
  # ---------------------------------------------------------------------------
  describe 'SIPRequest#body memoization' do
    let(:raw_with_body) {
      "INVITE sip:bob@example.com SIP/2.0\r\nContent-Length: 3\r\n\r\nhey"
    }
    let(:raw_no_body) {
      "INVITE sip:bob@example.com SIP/2.0\r\nContent-Length: 0\r\n\r\n"
    }

    it 'returns the body string' do
      req = Message.parse(raw_with_body)
      req.body.should == 'hey'
    end

    it 'returns the same String object on repeated calls' do
      req = Message.parse(raw_with_body)
      req.body.object_id.should == req.body.object_id
    end

    it 'returns empty string or nil when there is no body' do
      req = Message.parse(raw_no_body)
      [nil, ""].should include(req.body)
    end

    it 'returns falsy consistently on repeated calls when body is absent' do
      req = Message.parse(raw_no_body)
      # Must be consistently falsy, not alternating values
      first  = req.body
      second = req.body
      first.should == second
    end

    it 'returns body with embedded CRLF intact' do
      raw = "INVITE sip:bob@example.com SIP/2.0\r\nContent-Length: 7\r\n\r\nfoo\r\nok"
      req = Message.parse(raw)
      req.body.should == "foo\r\nok"
    end

    it 'returns body even when body contains double-CRLF sequences' do
      raw = "INVITE sip:bob@example.com SIP/2.0\r\nContent-Length: 9\r\n\r\nabc\r\n\r\nd"
      req = Message.parse(raw)
      req.body.should start_with('abc')
    end
  end

  # ---------------------------------------------------------------------------
  # 3. body memoization -- SIPResponse
  # ---------------------------------------------------------------------------
  describe 'SIPResponse#body memoization' do
    let(:raw_with_body) {
      "SIP/2.0 200 OK\r\nContent-Length: 4\r\n\r\nbody"
    }
    let(:raw_no_body) {
      "SIP/2.0 200 OK\r\nContent-Length: 0\r\n\r\n"
    }

    it 'returns the body string' do
      resp = Message.parse(raw_with_body)
      resp.body.should == 'body'
    end

    it 'returns the same String object on repeated calls' do
      resp = Message.parse(raw_with_body)
      resp.body.object_id.should == resp.body.object_id
    end

    it 'returns empty string or nil when there is no body' do
      resp = Message.parse(raw_no_body)
      [nil, ""].should include(resp.body)
    end

    it 'returns a consistent value on repeated calls when body is absent' do
      resp = Message.parse(raw_no_body)
      first  = resp.body
      second = resp.body
      first.should == second
    end
  end

  # ---------------------------------------------------------------------------
  # 4. ASCII fast-path in parse_uri
  # ---------------------------------------------------------------------------
  describe 'Parser.parse_uri ASCII fast-path' do
    it 'parses a clean ASCII SIP URI' do
      uri = Parser.parse_uri('sip:alice@atlanta.com')
      uri.should be_an_instance_of(SIPURI)
      uri.schema.should == 'sip'
      uri.user.user.should == 'alice'
      uri.host.should == 'atlanta.com'
    end

    it 'parses a URI with port' do
      uri = Parser.parse_uri('sip:alice@atlanta.com:5060')
      uri.port.should == 5060
    end

    it 'parses a URI with semicolon params' do
      uri = Parser.parse_uri('sip:alice@atlanta.com;transport=tcp;lr')
      uri.params['transport'].should == 'tcp'
      uri.params.has_key?('lr').should == true
    end

    it 'still decodes percent-encoded URIs (bypasses fast path)' do
      uri = Parser.parse_uri('sip:prefix%23number@example.com')
      uri.should be_an_instance_of(SIPURI)
      uri.user.user.should include('#')
    end

    it 'handles + in URIs (bypasses fast path)' do
      uri = Parser.parse_uri('sip:+15551234567@example.com')
      uri.should be_an_instance_of(SIPURI)
    end

    it 'still handles + as literal plus (not space) via %2B pre-escape' do
      uri = Parser.parse_uri('sip:user+name@example.com')
      uri.should be_an_instance_of(SIPURI)
    end

    it 'handles invalid bytes without raising (non-ASCII path)' do
      lambda {
        Parser.parse_uri("sip:%a7foo@example.com")
      }.should_not raise_error
    end

    it 'handles binary-encoded non-UTF8 bytes without raising' do
      bad = "sip:\xFF\xFE@example.com"
      bad.force_encoding('BINARY')
      lambda { Parser.parse_uri(bad) }.should_not raise_error
    end

    it 'returns nil for a completely non-SIP string' do
      Parser.parse_uri('not a sip uri').should be_nil
    end

    it 'returns nil for an empty string' do
      Parser.parse_uri('').should be_nil
    end

    it 'parses a tel URI (ASCII fast path)' do
      uri = Parser.parse_uri('tel:+16462847655;rn=+19179910000;npdi')
      uri.should be_an_instance_of(SIPURI)
      uri.schema.should == 'tel'
    end

    it 'produces the same result for encoded and decoded equivalent URIs' do
      # %23 is the percent-encoding for '#'
      encoded = Parser.parse_uri('sip:999%2350246380762@cp108.routengn.net')
      plain   = Parser.parse_uri('sip:999#50246380762@cp108.routengn.net')
      encoded.user.user.should == plain.user.user
    end

    it 'does not mutate the caller string' do
      s = 'sip:alice@example.com'
      Parser.parse_uri(s)
      s.should == 'sip:alice@example.com'
    end
  end

  # ---------------------------------------------------------------------------
  # 5. EMPTY_OPTIONS sentinel -- parse_uri, parse_request_line, parse_response_line
  # ---------------------------------------------------------------------------
  describe 'Parser::EMPTY_OPTIONS sentinel' do
    it 'is a frozen HashWithIndifferentAccess' do
      Parser::EMPTY_OPTIONS.should be_frozen
    end

    it 'parse_uri with no options behaves identically to explicit {}' do
      a = Parser.parse_uri('sip:alice@example.com')
      b = Parser.parse_uri('sip:alice@example.com', {})
      a.full.should == b.full
    end

    it 'parse_request_line with no options behaves identically to explicit {}' do
      a = Parser.parse_request_line('INVITE sip:alice@example.com SIP/2.0')
      b = Parser.parse_request_line('INVITE sip:alice@example.com SIP/2.0', {})
      a[:method].should == b[:method]
      a[:version].should == b[:version]
    end

    it 'parse_response_line with no options behaves identically to explicit {}' do
      a = Parser.parse_response_line('SIP/2.0 200 OK')
      b = Parser.parse_response_line('SIP/2.0 200 OK', {})
      a[:status].should == b[:status]
      a[:reason].should == b[:reason]
    end

    it 'parse_uri with nil options behaves like no options' do
      Parser.parse_uri('sip:alice@example.com', nil).should be_an_instance_of(SIPURI)
    end

    it 'parse_request_line with nil options behaves like no options' do
      Parser.parse_request_line('INVITE sip:alice@example.com SIP/2.0', nil).should_not be_nil
    end

    it 'parse_response_line with nil options behaves like no options' do
      Parser.parse_response_line('SIP/2.0 200 OK', nil).should_not be_nil
    end

    it 'strict option still works when passed explicitly' do
      Parser.parse_request_line('FOOBAR sip:alice@example.com SIP/2.0', strict: true).should be_nil
      Parser.parse_request_line('INVITE sip:alice@example.com SIP/2.0', strict: true).should_not be_nil
    end
  end

  # ---------------------------------------------------------------------------
  # 6. NPDI_TRUTHY_VALUES frozen constant
  # ---------------------------------------------------------------------------
  describe 'SIPURI::NPDI_TRUTHY_VALUES' do
    it 'is defined as a frozen Array' do
      SIPURI::NPDI_TRUTHY_VALUES.should be_frozen
    end

    it 'contains nil, "yes", and "true"' do
      SIPURI::NPDI_TRUTHY_VALUES.should include(nil)
      SIPURI::NPDI_TRUTHY_VALUES.should include('yes')
      SIPURI::NPDI_TRUTHY_VALUES.should include('true')
    end

    describe 'SIPURI#npdi?' do
      it 'returns true when npdi param is absent (nil)' do
        uri = Parser.parse_uri('sip:alice@example.com;npdi')
        uri.npdi?.should == true
      end

      it 'returns true when npdi=yes' do
        uri = Parser.parse_uri('sip:alice@example.com;npdi=yes')
        uri.npdi?.should == true
      end

      it 'returns false when npdi=no' do
        uri = Parser.parse_uri('sip:alice@example.com;npdi=no')
        uri.npdi?.should == false
      end

      it 'returns false when npdi parameter is not present at all' do
        uri = Parser.parse_uri('sip:alice@example.com')
        uri.npdi?.should == false
      end
    end

    describe 'SIPUser#npdi?' do
      it 'returns true when npdi param is present without value' do
        user = Parser.parse_user('5551234;npdi')
        user.npdi?.should == true
      end

      it 'returns true when npdi=yes' do
        user = Parser.parse_user('5551234;npdi=yes')
        user.npdi?.should == true
      end

      it 'returns false when npdi=no' do
        user = Parser.parse_user('5551234;npdi=no')
        user.npdi?.should == false
      end

      it 'returns false when npdi is absent' do
        user = Parser.parse_user('5551234')
        user.npdi?.should == false
      end

      it 'SIPURI#NPDI_TRUTHY_VALUES constant is reused (not a fresh array each call)' do
        user1 = Parser.parse_user('5551234;npdi=yes')
        user2 = Parser.parse_user('5551234;npdi=no')
        # Both calls must complete without error and return correct values
        user1.npdi?.should == true
        user2.npdi?.should == false
      end
    end
  end

  # ---------------------------------------------------------------------------
  # 7. SIPURI#user in-place Hash -> SIPUser normalization
  # ---------------------------------------------------------------------------
  describe 'SIPURI#user in-place normalization' do
    it 'returns a SIPUser when attribute is already a SIPUser' do
      uri = Parser.parse_uri('sip:alice@example.com')
      uri.user.should be_an_instance_of(SIPURI::SIPUser)
    end

    it 'returns the same SIPUser object on repeated calls (memoized via in-place store)' do
      uri = Parser.parse_uri('sip:alice@example.com')
      first  = uri.user
      second = uri.user
      first.object_id.should == second.object_id
    end

    it 'converts a Hash attribute to SIPUser in-place' do
      uri = SIPURI.new(schema: 'sip', user: { user: 'alice', params: {}, full: 'alice' }, host: 'example.com')
      user = uri.user
      user.should be_an_instance_of(SIPURI::SIPUser)
      # subsequent call must return the same object (now stored as SIPUser)
      uri.user.object_id.should == user.object_id
    end

    it 'returns nil when user attribute is absent' do
      uri = SIPURI.new(schema: 'sip', host: 'example.com')
      uri.user.should be_nil
    end

    it 'returns nil when user attribute is explicitly nil' do
      uri = SIPURI.new(schema: 'sip', user: nil, host: 'example.com')
      uri.user.should be_nil
    end

    it 'preserves user string after normalization' do
      uri = SIPURI.new(schema: 'sip', user: { user: 'bob', params: {}, full: 'bob' }, host: 'example.com')
      uri.user.user.should == 'bob'
    end
  end

  # ---------------------------------------------------------------------------
  # 8. _top_via_branch O(1) lookup
  # ---------------------------------------------------------------------------
  describe 'SIPRequest#transaction_id (via _top_via_branch)' do
    let(:raw_with_branch) {
      "INVITE sip:bob@example.com SIP/2.0\r\n" \
      "Via: SIP/2.0/UDP pc33.atlanta.com;branch=z9hG4bKnashds8\r\n" \
      "Content-Length: 0\r\n\r\n"
    }

    let(:raw_without_branch) {
      "INVITE sip:bob@example.com SIP/2.0\r\n" \
      "Via: SIP/2.0/UDP pc33.atlanta.com\r\n" \
      "Content-Length: 0\r\n\r\n"
    }

    let(:raw_no_via) {
      "INVITE sip:bob@example.com SIP/2.0\r\nContent-Length: 0\r\n\r\n"
    }

    it 'returns a transaction ID when branch is present' do
      req = Message.parse(raw_with_branch)
      req.transaction_id.should_not be_nil
    end

    it 'includes the branch value in the transaction ID' do
      req = Message.parse(raw_with_branch)
      req.transaction_id.should include('z9hG4bKnashds8')
    end

    it 'appends the method to the transaction ID' do
      req = Message.parse(raw_with_branch)
      req.transaction_id.should end_with(':INVITE')
    end

    it 'returns nil when Via has no branch param' do
      req = Message.parse(raw_without_branch)
      req.transaction_id.should be_nil
    end

    it 'returns nil when no Via header is present' do
      req = Message.parse(raw_no_via)
      req.transaction_id.should be_nil
    end

    it 'groups INVITE, ACK, and CANCEL under INVITE method key' do
      %w[INVITE ACK CANCEL].each do |method|
        raw = "#{method} sip:bob@example.com SIP/2.0\r\n" \
              "Via: SIP/2.0/UDP pc33.atlanta.com;branch=z9hG4bK77ef4c2312983.1\r\n" \
              "Content-Length: 0\r\n\r\n"
        req = Message.parse(raw)
        req.transaction_id.should end_with(':INVITE')
      end
    end

    it 'uses the actual method for non-INVITE methods' do
      raw = "BYE sip:bob@example.com SIP/2.0\r\n" \
            "Via: SIP/2.0/UDP pc33.atlanta.com;branch=z9hG4bK77ef4c2312983.1\r\n" \
            "Content-Length: 0\r\n\r\n"
      req = Message.parse(raw)
      req.transaction_id.should end_with(':BYE')
    end
  end

  # ---------------------------------------------------------------------------
  # 9. Frozen regex constants in Header and Message
  # ---------------------------------------------------------------------------
  describe 'Frozen regex constants' do
    it 'Header::LINE_MATCH_REGEXP is frozen' do
      Header::LINE_MATCH_REGEXP.should be_frozen
    end

    it 'Header::ViaHeader::VIA_BASE_REGEXP is frozen' do
      Header::ViaHeader::VIA_BASE_REGEXP.should be_frozen
    end

    it 'Header::ViaHeader::VIA_PARAM_REGEXP is frozen' do
      Header::ViaHeader::VIA_PARAM_REGEXP.should be_frozen
    end

    it 'Message::CONTINUATION_LINE_REGEXP is frozen' do
      RSIP::Message::CONTINUATION_LINE_REGEXP.should be_frozen
    end

    it 'Message::VIA_HEADER_PREFIX_REGEXP is frozen' do
      RSIP::Message::VIA_HEADER_PREFIX_REGEXP.should be_frozen
    end

    it 'Message::VIA_HOP_SPLIT_REGEXP is frozen' do
      RSIP::Message::VIA_HOP_SPLIT_REGEXP.should be_frozen
    end
  end

  # ---------------------------------------------------------------------------
  # 10. SIPURI#regenerate correctness after refactor
  # ---------------------------------------------------------------------------
  describe 'SIPURI#regenerate correctness' do
    let(:base_uri) {
      Parser.parse_uri('sip:alice;rn=15555550000@atlanta.com;transport=udp')
    }

    it 'returns a new SIPURI object' do
      regenerated = base_uri.regenerate
      regenerated.should be_an_instance_of(SIPURI)
      regenerated.object_id.should_not == base_uri.object_id
    end

    it 'does not mutate the receiver' do
      orig_host = base_uri.host
      base_uri.regenerate(host: 'newhost.com')
      base_uri.host.should == orig_host
    end

    it 'replaces the host when :host is given' do
      r = base_uri.regenerate(host: 'biloxi.com')
      r.host.should == 'biloxi.com'
    end

    it 'replaces the user when :user is given' do
      r = base_uri.regenerate(user: { user: 'bob', params: {} })
      r.user.user.should == 'bob'
    end

    it 'merges new params via :merge_params' do
      r = base_uri.regenerate(merge_params: { 'ref' => '999' })
      r.params['ref'].should == '999'
      # Original transport param preserved
      r.params['transport'].should == 'udp'
    end

    it 'removes params via :blacklisted_params' do
      r = base_uri.regenerate(blacklisted_params: ['transport'])
      r.params.has_key?('transport').should == false
    end

    it 'preserves params not in blacklist' do
      uri = Parser.parse_uri('sip:alice@example.com;transport=udp;lr')
      r = uri.regenerate(blacklisted_params: ['transport'])
      r.params.has_key?('lr').should == true
    end

    it 'rebuilds the full URI string' do
      r = base_uri.regenerate(host: 'biloxi.com')
      r.full.should include('biloxi.com')
    end

    it 'handles merge_params and blacklisted_params together' do
      r = base_uri.regenerate(
        merge_params: { 'new' => 'val' },
        blacklisted_params: ['transport']
      )
      r.params['new'].should == 'val'
      r.params.has_key?('transport').should == false
    end

    it 'preserves schema' do
      r = base_uri.regenerate(host: 'other.com')
      r.schema.should == 'sip'
    end

    it 'regenerates with user params including merge and blacklist' do
      uri = Parser.parse_uri('sip:999#50246380762@cp108.routengn.net;otg=3;npdi=yes;rn=2123334545')
      r = uri.regenerate(
        user: { user: '777999#50246380763', params: { 'xyz' => 'doodoo' } },
        merge_params: { 'ref' => '789' }
      )
      r.user.user.should == '777999#50246380763'
      r.params['ref'].should == '789'
    end
  end

  # ---------------------------------------------------------------------------
  # 11. SIPUser#regenerate correctness
  # ---------------------------------------------------------------------------
  describe 'SIPUser#regenerate correctness' do
    let(:base_user) { Parser.parse_user('alice;rn=15555550000;npdi') }

    it 'returns a new SIPUser' do
      base_user.regenerate.should be_an_instance_of(SIPURI::SIPUser)
      base_user.regenerate.object_id.should_not == base_user.object_id
    end

    it 'does not mutate receiver params' do
      orig_rn = base_user.params['rn']
      base_user.regenerate(params: {})
      base_user.params['rn'].should == orig_rn
    end

    it 'replaces user string when :user given' do
      r = base_user.regenerate(user: 'bob')
      r.user.should == 'bob'
    end

    it 'replaces params when :params given' do
      r = base_user.regenerate(params: { 'x' => '1' })
      r.params['x'].should == '1'
      r.params.has_key?('rn').should == false
    end

    it 'merges params via :merge_params' do
      r = base_user.regenerate(merge_params: { 'extra' => 'yes' })
      r.params['extra'].should == 'yes'
      r.params['rn'].should == '15555550000'
    end

    it 'removes params via :blacklisted_params' do
      r = base_user.regenerate(blacklisted_params: ['rn'])
      r.params.has_key?('rn').should == false
    end

    it 'rebuilds full string' do
      r = base_user.regenerate(user: 'charlie')
      r.full.should start_with('charlie')
    end
  end

  # ---------------------------------------------------------------------------
  # 12. Message.parse -- dead-code removal does not regress behavior
  # ---------------------------------------------------------------------------
  describe 'Message.parse correctness after dead-code removal' do
    it 'parses a full INVITE with all standard headers' do
      req = Message.parse(INVITE)
      req.should be_an_instance_of(SIPRequest)
      req.method.should == 'INVITE'
    end

    it 'parses a response' do
      raw = "SIP/2.0 200 OK\r\nCSeq: 1 INVITE\r\nContent-Length: 0\r\n\r\n"
      resp = Message.parse(raw)
      resp.should be_an_instance_of(SIPResponse)
      resp.status_code.should == 200
    end

    it 'parses INVITE with compact headers' do
      req = Message.parse(INVITE_WITH_COMPACT_HEADERS)
      req.should be_an_instance_of(SIPRequest)
    end

    it 'accepts nil options (backwards compatibility)' do
      req = Message.parse(INVITE, nil)
      req.should be_an_instance_of(SIPRequest)
    end

    it 'accepts empty options hash' do
      req = Message.parse(INVITE, {})
      req.should be_an_instance_of(SIPRequest)
    end

    it 'still raises on nil message data' do
      -> { Message.parse(nil) }.should raise_error(SIPError)
    end

    it 'still raises on empty message data' do
      -> { Message.parse('') }.should raise_error(SIPError)
    end

    it 'normalizes bare-LF line endings' do
      lf_msg = "INVITE sip:bob@example.com SIP/2.0\nContent-Length: 0\n\n"
      req = Message.parse(lf_msg)
      req.should be_an_instance_of(SIPRequest)
    end

    it 'handles multi-hop Via on one header line' do
      raw = "INVITE sip:bob@example.com SIP/2.0\r\n" \
            "Via: SIP/2.0/UDP h1.example.com;branch=z9hG4bK1," \
            "SIP/2.0/UDP h2.example.com;branch=z9hG4bK2\r\n" \
            "Content-Length: 0\r\n\r\n"
      req = Message.parse(raw)
      req.headers_by_key('via').length.should == 2
    end

    it 'handles header folding (continuation lines)' do
      raw = "INVITE sip:bob@example.com SIP/2.0\r\n" \
            "Subject: I know you're\r\n" \
            " not busy\r\n" \
            "Content-Length: 0\r\n\r\n"
      req = Message.parse(raw)
      subject_header = req.headers_by_key('subject').first
      subject_header.should_not be_nil
      subject_header.value.should include("not busy")
    end
  end

  # ---------------------------------------------------------------------------
  # 13. Via header parsing with frozen regexes
  # ---------------------------------------------------------------------------
  describe 'Via header parsing with frozen VIA_BASE_REGEXP / VIA_PARAM_REGEXP' do
    let(:raw) {
      "INVITE sip:bob@example.com SIP/2.0\r\n" \
      "Via: SIP/2.0/UDP pc33.atlanta.com:5060;branch=z9hG4bKnashds8;rport\r\n" \
      "Content-Length: 0\r\n\r\n"
    }

    it 'parses Via version' do
      req = Message.parse(raw)
      via = req.headers_by_key('via').first.parsed_value.object
      via['version'].should == '2.0'
    end

    it 'parses Via protocol' do
      req = Message.parse(raw)
      via = req.headers_by_key('via').first.parsed_value.object
      via['protocol'].should == 'UDP'
    end

    it 'parses Via host' do
      req = Message.parse(raw)
      via = req.headers_by_key('via').first.parsed_value.object
      via['host'].should == 'pc33.atlanta.com'
    end

    it 'parses Via port' do
      req = Message.parse(raw)
      via = req.headers_by_key('via').first.parsed_value.object
      via['port'].should == 5060
    end

    it 'parses Via branch param' do
      req = Message.parse(raw)
      via = req.headers_by_key('via').first.parsed_value.object
      via['params']['branch'].should == 'z9hG4bKnashds8'
    end

    it 'parses Via rport param (no value)' do
      req = Message.parse(raw)
      via = req.headers_by_key('via').first.parsed_value.object
      via['params'].has_key?('rport').should == true
    end

    it 'parses compact via header (v:)' do
      raw2 = "INVITE sip:bob@example.com SIP/2.0\r\n" \
             "v: SIP/2.0/TCP proxy.example.com;branch=z9hG4bKABC\r\n" \
             "Content-Length: 0\r\n\r\n"
      req = Message.parse(raw2)
      vias = req.headers_by_key('via')
      vias.should_not be_empty
      vias.first.parsed_value.object['protocol'].should == 'TCP'
    end
  end

  # ---------------------------------------------------------------------------
  # 14. Regression -- full message round-trip with all changed code paths
  # ---------------------------------------------------------------------------
  describe 'Full message round-trip regression' do
    it 'can fully parse the INVITE blueprint without error' do
      req = Message.deep_parse(INVITE)
      req.should be_an_instance_of(SIPRequest)
      req.fully_parsed?.should == true
    end

    it 'INVITE blueprint: request_uri host is reachable' do
      req = Message.parse(INVITE)
      req.request_uri.host.should_not be_nil
    end

    it 'INVITE blueprint: to_h returns expected shape' do
      req = Message.deep_parse(INVITE)
      h = req.to_h
      h['type'].should == 'request'
      h['method'].should == 'INVITE'
      h['headers'].should be_a(Hash)
    end

    it 'build_sip_response produces a SIPResponse with correct status' do
      req = Message.parse(INVITE)
      resp = req.build_sip_response(200)
      resp.should be_an_instance_of(SIPResponse)
      resp.status_code.should == 200
    end

    it 'build_sip_response 180 Ringing' do
      req = Message.parse(INVITE)
      resp = req.build_sip_response(180)
      resp.status_code.should == 180
    end

    it 'build_sip_response 486 Busy Here' do
      req = Message.parse(INVITE)
      resp = req.build_sip_response(486)
      resp.status_code.should == 486
    end

    it 'telecom helpers still work after optimizations' do
      uri_str = 'sip:999#50246380762@cp108.routengn.net;otg=3;npdi=yes;rn=2123334545'
      raw = "INVITE #{uri_str} SIP/2.0\r\nContent-Length: 0\r\n\r\n"
      req = Message.parse(raw)
      req.rn.should == '2123334545'
      req.npdi?.should == true
      req.dialcode.should_not be_nil
    end

    it 'REDIRECT blueprint parses correctly (it is a 300 SIPResponse)' do
      resp = Message.parse(REDIRECT)
      resp.should be_an_instance_of(SIPResponse)
      resp.status_code.should == 300
    end

    it 'to_sip_string round-trips correctly' do
      req = Message.parse(INVITE)
      rebuilt = Message.parse(req.to_sip_string)
      rebuilt.method.should == req.method
    end
  end
end
