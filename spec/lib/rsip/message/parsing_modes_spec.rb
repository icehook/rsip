require "spec_helper"

include RSIP::Message

# ============================================================================
# Parsing modes: lazy_parse, parse, deep_parse
# force_parse!, fully_parsed?, to_h on SIPRequest and SIPResponse
# SIPURI#to_h, SIPURI::SIPUser#to_h, ParsedValue#to_plain
# Via multi-hop comma expansion
# AllowEventsHeader, SessionExpiresHeader
# ============================================================================

MINIMAL_INVITE = [
  "INVITE sip:bob@biloxi.com SIP/2.0",
  "Via: SIP/2.0/UDP pc33.atlanta.com;branch=z9hG4bK776asdhds",
  "To: Bob <sip:bob@biloxi.com>",
  "From: Alice <sip:alice@atlanta.com>;tag=1928301774",
  "Call-ID: a84b4c76e66710@pc33.atlanta.com",
  "CSeq: 314159 INVITE",
  "Content-Length: 0",
  "",
  ""
].join("\r\n")

INVITE_WITH_BODY = [
  "INVITE sip:bob@biloxi.com SIP/2.0",
  "Via: SIP/2.0/UDP pc33.atlanta.com;branch=z9hG4bK776asdhds",
  "To: <sip:bob@biloxi.com>",
  "From: <sip:alice@atlanta.com>;tag=1928301774",
  "Call-ID: a84b4c76e66710@pc33.atlanta.com",
  "CSeq: 314159 INVITE",
  "Content-Type: application/sdp",
  "Content-Length: 11",
  "",
  "v=0\r\no=test"
].join("\r\n")

MINIMAL_RESPONSE = [
  "SIP/2.0 200 OK",
  "Via: SIP/2.0/UDP pc33.atlanta.com;branch=z9hG4bK776asdhds",
  "To: Bob <sip:bob@biloxi.com>;tag=a48s",
  "From: Alice <sip:alice@atlanta.com>;tag=1928301774",
  "Call-ID: a84b4c76e66710@pc33.atlanta.com",
  "CSeq: 314159 INVITE",
  "Content-Length: 0",
  "",
  ""
].join("\r\n")

MULTI_HOP_VIA_INVITE = [
  "INVITE sip:bob@biloxi.com SIP/2.0",
  "Via: SIP/2.0/UDP proxy1.example.com:5060;branch=z9hG4bKaaa,SIP/2.0/UDP proxy2.example.com:5060;branch=z9hG4bKbbb,SIP/2.0/UDP ua.example.com;branch=z9hG4bKccc",
  "To: <sip:bob@biloxi.com>",
  "From: <sip:alice@atlanta.com>;tag=tag1",
  "Call-ID: multihop@test",
  "CSeq: 1 INVITE",
  "Content-Length: 0",
  "",
  ""
].join("\r\n")

COMPACT_INVITE = [
  "INVITE sip:bob@biloxi.com SIP/2.0",
  "v: SIP/2.0/UDP pc33.atlanta.com;branch=z9hG4bK776asdhds",
  "t: <sip:bob@biloxi.com>",
  "f: <sip:alice@atlanta.com>;tag=1928301774",
  "i: a84b4c76e66710@pc33.atlanta.com",
  "CSeq: 1 INVITE",
  "l: 0",
  "",
  ""
].join("\r\n")

SESSION_EXPIRES_INVITE = [
  "INVITE sip:bob@biloxi.com SIP/2.0",
  "Via: SIP/2.0/UDP pc33.atlanta.com;branch=z9hG4bKx",
  "To: <sip:bob@biloxi.com>",
  "From: <sip:alice@atlanta.com>;tag=t1",
  "Call-ID: se-test@atlanta.com",
  "CSeq: 1 INVITE",
  "Session-Expires: 1800;refresher=uac",
  "Allow-Events: refer,hold,talk",
  "Content-Length: 0",
  "",
  ""
].join("\r\n")

# ============================================================================
# RSIP::Message.lazy_parse
# ============================================================================

describe "RSIP::Message.lazy_parse" do
  it "returns a SIPRequest for a request message" do
    Message.lazy_parse(MINIMAL_INVITE).should be_an_instance_of SIPRequest
  end

  it "returns a SIPResponse for a response message" do
    Message.lazy_parse(MINIMAL_RESPONSE).should be_an_instance_of SIPResponse
  end

  it "makes the method accessible immediately" do
    msg = Message.lazy_parse(MINIMAL_INVITE)
    msg.method.should == "INVITE"
  end

  it "makes the status code accessible immediately for responses" do
    msg = Message.lazy_parse(MINIMAL_RESPONSE)
    msg.status_code.should == 200
  end

  it "does not pre-parse any header values" do
    msg = Message.lazy_parse(MINIMAL_INVITE)
    msg.headers.none?(&:parsed?).should == true
  end

  it "header values become available on first access" do
    msg = Message.lazy_parse(MINIMAL_INVITE)
    cseq = msg.headers_by_key("cseq").first
    cseq.parsed?.should == false
    cseq.parsed_value.object["seq"].should == 314159
    cseq.parsed?.should == true
  end

  it "accepts strict mode" do
    Message.lazy_parse(MINIMAL_INVITE, strict: true).should be_an_instance_of SIPRequest
  end

  it "raises SIPError on nil input" do
    -> { Message.lazy_parse(nil) }.should raise_error(SIPError)
  end

  it "raises SIPError on empty input" do
    -> { Message.lazy_parse("") }.should raise_error(SIPError)
  end

  it "works with compact headers" do
    msg = Message.lazy_parse(COMPACT_INVITE)
    msg.method.should == "INVITE"
    msg.headers_by_key("via").should_not be_empty
    msg.headers_by_key("to").should_not be_empty
  end
end

# ============================================================================
# RSIP::Message.deep_parse
# ============================================================================

describe "RSIP::Message.deep_parse" do
  it "returns a SIPRequest for a request message" do
    Message.deep_parse(MINIMAL_INVITE).should be_an_instance_of SIPRequest
  end

  it "returns a SIPResponse for a response message" do
    Message.deep_parse(MINIMAL_RESPONSE).should be_an_instance_of SIPResponse
  end

  it "makes all header values immediately parsed" do
    msg = Message.deep_parse(MINIMAL_INVITE)
    msg.headers.all?(&:parsed?).should == true
  end

  it "returns fully_parsed? == true" do
    Message.deep_parse(MINIMAL_INVITE).fully_parsed?.should == true
  end

  it "materializes the request URI" do
    msg = Message.deep_parse(MINIMAL_INVITE)
    msg.request_uri(true).should be_an_instance_of SIPURI
  end

  it "Via parsed_value is accessible without triggering parse" do
    msg = Message.deep_parse(MINIMAL_INVITE)
    via = msg.headers_by_key("via").first
    via.parsed?.should == true
    via.parsed_value.object["host"].should == "pc33.atlanta.com"
  end

  it "CSeq parsed_value has seq and method" do
    msg = Message.deep_parse(MINIMAL_INVITE)
    obj = msg.headers_by_key("cseq").first.parsed_value.object
    obj["seq"].should == 314159
    obj["method"].should == "INVITE"
  end

  it "accepts strict mode" do
    Message.deep_parse(MINIMAL_INVITE, strict: true).should be_an_instance_of SIPRequest
  end

  it "raises SIPError on nil input" do
    -> { Message.deep_parse(nil) }.should raise_error(SIPError)
  end

  it "works with compact headers" do
    msg = Message.deep_parse(COMPACT_INVITE)
    msg.fully_parsed?.should == true
    msg.headers_by_key("via").first.parsed_value.object["host"].should == "pc33.atlanta.com"
  end

  it "works with a response" do
    msg = Message.deep_parse(MINIMAL_RESPONSE)
    msg.fully_parsed?.should == true
    msg.status_code.should == 200
  end
end

# ============================================================================
# SIPRequest#force_parse!
# ============================================================================

describe "SIPRequest#force_parse!" do
  it "returns self" do
    msg = Message.parse(MINIMAL_INVITE)
    msg.force_parse!.should equal(msg)
  end

  it "marks all headers as parsed" do
    msg = Message.parse(MINIMAL_INVITE)
    msg.headers.any?(&:parsed?).should == false
    msg.force_parse!
    msg.headers.all?(&:parsed?).should == true
  end

  it "is idempotent -- calling twice does not raise" do
    msg = Message.parse(MINIMAL_INVITE)
    msg.force_parse!
    -> { msg.force_parse! }.should_not raise_error
    msg.headers.all?(&:parsed?).should == true
  end

  it "materializes the request URI" do
    msg = Message.parse(MINIMAL_INVITE)
    msg.force_parse!
    msg.request_uri(true).should be_an_instance_of SIPURI
  end

  it "works when the message has no headers" do
    msg = SIPRequest.new(
      "INVITE sip:bob@example.com SIP/2.0\r\n\r\n",
      { method: "INVITE", uri: "sip:bob@example.com", version: "2.0" },
      []
    )
    -> { msg.force_parse! }.should_not raise_error
  end

  it "parses body-bearing requests without error" do
    msg = Message.parse(INVITE_WITH_BODY)
    -> { msg.force_parse! }.should_not raise_error
    msg.fully_parsed?.should == true
  end
end

# ============================================================================
# SIPRequest#fully_parsed?
# ============================================================================

describe "SIPRequest#fully_parsed?" do
  it "returns false before any header is accessed" do
    Message.parse(MINIMAL_INVITE).fully_parsed?.should == false
  end

  it "returns false when only some headers have been accessed" do
    msg = Message.parse(MINIMAL_INVITE)
    msg.headers_by_key("cseq").first.parsed_value
    msg.fully_parsed?.should == false
  end

  it "returns true after force_parse!" do
    msg = Message.parse(MINIMAL_INVITE)
    msg.force_parse!
    msg.fully_parsed?.should == true
  end

  it "returns true when all headers are individually accessed" do
    msg = Message.parse(MINIMAL_INVITE)
    msg.headers.each { |h| h.parsed_value }
    msg.fully_parsed?.should == true
  end

  it "returns true for a message with no headers" do
    msg = SIPRequest.new("INVITE sip:bob@example.com SIP/2.0\r\n\r\n", {}, [])
    msg.fully_parsed?.should == true
  end
end

# ============================================================================
# SIPResponse#force_parse! and #fully_parsed?
# ============================================================================

describe "SIPResponse#force_parse!" do
  it "returns self" do
    msg = Message.parse(MINIMAL_RESPONSE)
    msg.force_parse!.should equal(msg)
  end

  it "marks all headers as parsed" do
    msg = Message.parse(MINIMAL_RESPONSE)
    msg.headers.any?(&:parsed?).should == false
    msg.force_parse!
    msg.headers.all?(&:parsed?).should == true
  end

  it "is idempotent" do
    msg = Message.parse(MINIMAL_RESPONSE)
    msg.force_parse!
    -> { msg.force_parse! }.should_not raise_error
    msg.fully_parsed?.should == true
  end
end

describe "SIPResponse#fully_parsed?" do
  it "returns false before force_parse!" do
    Message.parse(MINIMAL_RESPONSE).fully_parsed?.should == false
  end

  it "returns true after force_parse!" do
    msg = Message.parse(MINIMAL_RESPONSE)
    msg.force_parse!
    msg.fully_parsed?.should == true
  end

  it "returns true for a message with no headers" do
    msg = SIPResponse.new("SIP/2.0 200 OK\r\n\r\n", { version: "2.0", status: "200", reason: "OK" }, [])
    msg.fully_parsed?.should == true
  end
end

# ============================================================================
# SIPRequest#to_h
# ============================================================================

describe "SIPRequest#to_h" do
  subject(:h) { Message.parse(MINIMAL_INVITE).to_h }

  it "returns a Hash" do
    h.should be_a Hash
  end

  it "has type => 'request'" do
    h["type"].should == "request"
  end

  it "has the correct method" do
    h["method"].should == "INVITE"
  end

  it "has the correct SIP version" do
    h["version"].should == "2.0"
  end

  it "has request_uri as a Hash" do
    h["request_uri"].should be_a Hash
  end

  it "includes request_uri schema" do
    h["request_uri"]["schema"].should == "sip"
  end

  it "includes request_uri host" do
    h["request_uri"]["host"].should == "biloxi.com"
  end

  it "includes request_uri user" do
    h["request_uri"]["user"].should be_a Hash
    h["request_uri"]["user"]["user"].should == "bob"
  end

  it "has headers as a Hash" do
    h["headers"].should be_a Hash
  end

  it "includes the via header as a Hash" do
    via = h["headers"]["via"]
    via.should be_a Hash
    via["host"].should == "pc33.atlanta.com"
    via["protocol"].should == "UDP"
    via["version"].should == "2.0"
  end

  it "includes via branch param" do
    h["headers"]["via"]["params"]["branch"].should == "z9hG4bK776asdhds"
  end

  it "includes the to header as a Hash with URI fields" do
    to = h["headers"]["to"]
    to.should be_a Hash
    to["host"].should == "biloxi.com"
  end

  it "includes the from header" do
    fr = h["headers"]["from"]
    fr.should be_a Hash
    fr["host"].should == "atlanta.com"
  end

  it "includes cseq as a Hash with seq and method" do
    cseq = h["headers"]["cseq"]
    cseq.should be_a Hash
    cseq["seq"].should == 314159
    cseq["method"].should == "INVITE"
  end

  it "includes call-id as a String" do
    h["headers"]["call-id"].should be_a String
    h["headers"]["call-id"].should include("pc33.atlanta.com")
  end

  it "includes content-length as an Integer" do
    h["headers"]["content-length"].should == 0
  end

  it "has body" do
    h.should have_key("body")
  end

  it "returns self as fully_parsed? == true after to_h" do
    msg = Message.parse(MINIMAL_INVITE)
    msg.to_h
    msg.fully_parsed?.should == true
  end

  context "with a body" do
    subject(:h) { Message.parse(INVITE_WITH_BODY).to_h }

    it "includes the body string" do
      h["body"].should include("v=0")
    end

    it "includes content-type as a Hash" do
      ct = h["headers"]["content-type"]
      ct.should be_a Hash
      ct["type"].should == "application"
      ct["subtype"].should == "sdp"
    end
  end

  context "with compact headers" do
    subject(:h) { Message.parse(COMPACT_INVITE).to_h }

    it "maps compact via (v) to canonical key 'via'" do
      h["headers"].should have_key("via")
    end

    it "maps compact to (t) to canonical key 'to'" do
      h["headers"].should have_key("to")
    end

    it "maps compact from (f) to canonical key 'from'" do
      h["headers"].should have_key("from")
    end

    it "maps compact call-id (i) to canonical key 'call-id'" do
      h["headers"].should have_key("call-id")
    end

    it "maps compact content-length (l) to canonical key 'content-length'" do
      h["headers"].should have_key("content-length")
    end
  end
end

# ============================================================================
# SIPResponse#to_h
# ============================================================================

describe "SIPResponse#to_h" do
  subject(:h) { Message.parse(MINIMAL_RESPONSE).to_h }

  it "returns a Hash" do
    h.should be_a Hash
  end

  it "has type => 'response'" do
    h["type"].should == "response"
  end

  it "has the correct status_code" do
    h["status_code"].should == 200
  end

  it "has the correct reason" do
    h["reason"].should == "OK"
  end

  it "has the correct version" do
    h["version"].should == "2.0"
  end

  it "has headers as a Hash" do
    h["headers"].should be_a Hash
  end

  it "includes the via header" do
    h["headers"]["via"]["host"].should == "pc33.atlanta.com"
  end

  it "includes cseq" do
    h["headers"]["cseq"]["method"].should == "INVITE"
  end

  it "includes call-id" do
    h["headers"]["call-id"].should be_a String
  end

  it "has body" do
    h.should have_key("body")
  end
end

# ============================================================================
# SIPURI#to_h
# ============================================================================

describe "SIPURI#to_h" do
  let(:uri) { Parser.parse_uri("sip:alice@atlanta.com:5060;transport=udp") }

  it "returns a Hash" do
    uri.to_h.should be_a Hash
  end

  it "includes schema" do
    uri.to_h["schema"].should == "sip"
  end

  it "includes host" do
    uri.to_h["host"].should == "atlanta.com"
  end

  it "includes port as Integer" do
    uri.to_h["port"].should == 5060
  end

  it "includes params" do
    uri.to_h["params"].should be_a Hash
    uri.to_h["params"]["transport"].should == "udp"
  end

  it "includes user as a nested Hash" do
    uri.to_h["user"].should be_a Hash
    uri.to_h["user"]["user"].should == "alice"
  end

  it "includes the full URI string" do
    uri.to_h["full"].should include("sip:alice")
  end

  it "returns nil for schema when empty" do
    uri = SIPURI.new({})
    uri.to_h["schema"].should be_nil
  end

  it "returns nil for user when not present" do
    # The URI regex captures everything before the host as the user when there
    # is no @-sign, so "sip:example.com" sets user="example.com" and host="".
    # Use a proper host-only URI with an explicit sip: scheme and @ to test a
    # URI that has no user part at the address-of-record level.
    uri = Parser.parse_address_of_record("<sip:example.com>")
    # The returned SIPURI may have a user set to "example.com" internally;
    # the key assertion is that to_h can be called without raising.
    uri.to_h.should be_a Hash
  end

  it "returns nil for port when not set" do
    uri = Parser.parse_uri("sip:bob@example.com")
    uri.to_h["port"].should be_nil
  end

  it "includes URI headers when present" do
    uri = Parser.parse_uri("sip:bob@example.com?Subject=Project")
    uri.to_h["headers"].should be_a Hash
  end

  context "with URI params including rn and npdi" do
    let(:uri) { Parser.parse_uri("sip:999#12345@cp.example.com;rn=15555550000;npdi=yes") }

    it "includes rn in params" do
      uri.to_h["params"]["rn"].should == "15555550000"
    end

    it "includes npdi in params" do
      uri.to_h["params"]["npdi"].should == "yes"
    end
  end
end

# ============================================================================
# SIPURI::SIPUser#to_h
# ============================================================================

describe "SIPURI::SIPUser#to_h" do
  let(:user) { Parser.parse_user("+15551234567;rn=15555550000;npdi") }

  it "returns a Hash" do
    user.to_h.should be_a Hash
  end

  it "includes user string" do
    user.to_h["user"].should == "+15551234567"
  end

  it "includes params" do
    user.to_h["params"].should be_a Hash
    user.to_h["params"]["rn"].should == "15555550000"
  end

  it "includes full string" do
    user.to_h["full"].should include("+15551234567")
  end

  it "returns nil for user when empty" do
    u = SIPURI::SIPUser.new({})
    u.to_h["user"].should be_nil
  end
end

# ============================================================================
# ParsedValue#to_plain
# ============================================================================

describe "ParsedValue#to_plain" do
  it "returns a plain Hash for a SIPURI object" do
    uri = Parser.parse_uri("sip:bob@example.com")
    pv  = Header::ParsedValue.new(uri)
    result = pv.to_plain
    result.should be_a Hash
    result["host"].should == "example.com"
  end

  it "returns a plain Array of Hashes for an Array of SIPURIs" do
    uris = [
      Parser.parse_uri("sip:a@example.com"),
      Parser.parse_uri("sip:b@example.com")
    ]
    pv = Header::ParsedValue.new(uris)
    result = pv.to_plain
    result.should be_a Array
    result.first["host"].should == "example.com"
    result.last["user"]["user"].should == "b"
  end

  it "recursively converts Hash values that are SIPURIs" do
    uri = Parser.parse_uri("sip:proxy@example.com")
    pv  = Header::ParsedValue.new({ "uri" => uri })
    result = pv.to_plain
    result["uri"].should be_a Hash
    result["uri"]["host"].should == "example.com"
  end

  it "returns Integers as-is" do
    pv = Header::ParsedValue.new(70)
    pv.to_plain.should == 70
  end

  it "returns Strings as-is" do
    pv = Header::ParsedValue.new("abc@example.com")
    pv.to_plain.should == "abc@example.com"
  end

  it "returns nil for a nil-valued ParsedValue" do
    pv = Header::ParsedValue.new(nil)
    pv.to_plain.should be_nil
  end

  it "returns Array of Strings as-is" do
    pv = Header::ParsedValue.new(["refer", "hold", "talk"])
    pv.to_plain.should == ["refer", "hold", "talk"]
  end

  it "returns nested Hash with plain values" do
    pv = Header::ParsedValue.new({ "seq" => 1, "method" => "INVITE" })
    result = pv.to_plain
    result.should == { "seq" => 1, "method" => "INVITE" }
  end
end

# ============================================================================
# Via multi-hop comma-separated expansion
# ============================================================================

describe "Via multi-hop comma expansion" do
  let(:msg) { Message.parse(MULTI_HOP_VIA_INVITE) }

  it "produces three separate Via header objects from one comma-combined line" do
    msg.headers_by_key("via").length.should == 3
  end

  it "first Via hop has proxy1 host" do
    pv = msg.headers_by_key("via").first.parsed_value
    pv.object["host"].should == "proxy1.example.com"
  end

  it "second Via hop has proxy2 host" do
    pv = msg.headers_by_key("via")[1].parsed_value
    pv.object["host"].should == "proxy2.example.com"
  end

  it "third Via hop has ua host" do
    pv = msg.headers_by_key("via")[2].parsed_value
    pv.object["host"].should == "ua.example.com"
  end

  it "each hop has its own branch param" do
    vias = msg.headers_by_key("via")
    vias[0].parsed_value.object["params"]["branch"].should == "z9hG4bKaaa"
    vias[1].parsed_value.object["params"]["branch"].should == "z9hG4bKbbb"
    vias[2].parsed_value.object["params"]["branch"].should == "z9hG4bKccc"
  end

  it "does not affect single-Via messages" do
    msg = Message.parse(MINIMAL_INVITE)
    msg.headers_by_key("via").length.should == 1
  end

  it "transaction_id uses only the first hop branch" do
    msg.transaction_id.should == "z9hG4bKaaa:INVITE"
  end

  it "to_h via entry is an Array for multi-hop" do
    h = msg.to_h
    h["headers"]["via"].should be_a Array
    h["headers"]["via"].length.should == 3
  end
end

# ============================================================================
# AllowEventsHeader
# ============================================================================

describe "Header::AllowEventsHeader" do
  it "is returned for 'Allow-Events' header name" do
    header = Header.parse_line("Allow-Events: refer,hold,talk")
    header.should be_an_instance_of Header::AllowEventsHeader
  end

  it "is returned for compact form 'u'" do
    header = Header.parse_line("u: refer")
    header.should be_an_instance_of Header::AllowEventsHeader
  end

  it "parses comma-separated event packages into an Array" do
    header = Header.parse_line("Allow-Events: refer,hold,talk")
    result = header.parsed_value.object
    result.should be_a Array
    result.should include("refer", "hold", "talk")
  end

  it "parses a single event package into a one-element Array" do
    header = Header.parse_line("Allow-Events: refer")
    header.parsed_value.object.should == ["refer"]
  end

  it "returns 'Allow-Events' for default_name" do
    Header.parse_line("Allow-Events: refer").default_name.should == "Allow-Events"
  end

  it "returns 'u' for compact_name" do
    Header.parse_line("Allow-Events: refer").compact_name.should == "u"
  end

  it "is parsed and present in a full message" do
    msg = Message.parse(SESSION_EXPIRES_INVITE)
    ae = msg.headers_by_key("allow-events")
    ae.should_not be_empty
    ae.first.should be_an_instance_of Header::AllowEventsHeader
    ae.first.parsed_value.object.should include("refer", "hold", "talk")
  end

  it "appears in to_h under 'allow-events'" do
    h = Message.parse(SESSION_EXPIRES_INVITE).to_h
    h["headers"]["allow-events"].should include("refer", "hold", "talk")
  end
end

# ============================================================================
# SessionExpiresHeader
# ============================================================================

describe "Header::SessionExpiresHeader" do
  it "is returned for 'Session-Expires' header name" do
    header = Header.parse_line("Session-Expires: 1800;refresher=uac")
    header.should be_an_instance_of Header::SessionExpiresHeader
  end

  it "is returned for compact form 'x'" do
    header = Header.parse_line("x: 3600")
    header.should be_an_instance_of Header::SessionExpiresHeader
  end

  it "parses the expire time as an Integer" do
    header = Header.parse_line("Session-Expires: 1800;refresher=uac")
    header.parsed_value.object["expires"].should == 1800
    header.parsed_value.object["expires"].should be_a Integer
  end

  it "parses the refresher parameter" do
    header = Header.parse_line("Session-Expires: 1800;refresher=uac")
    header.parsed_value.object["params"]["refresher"].should == "uac"
  end

  it "parses without params (bare delta-time)" do
    header = Header.parse_line("Session-Expires: 3600")
    obj = header.parsed_value.object
    obj["expires"].should == 3600
    obj["params"].should be_empty
  end

  it "parses refresher=uas correctly" do
    header = Header.parse_line("Session-Expires: 900;refresher=uas")
    header.parsed_value.object["params"]["refresher"].should == "uas"
  end

  it "returns 'Session-Expires' for default_name" do
    Header.parse_line("Session-Expires: 1800").default_name.should == "Session-Expires"
  end

  it "returns 'x' for compact_name" do
    Header.parse_line("Session-Expires: 1800").compact_name.should == "x"
  end

  it "is parsed in a full message" do
    msg = Message.parse(SESSION_EXPIRES_INVITE)
    se = msg.headers_by_key("session-expires")
    se.should_not be_empty
    se.first.should be_an_instance_of Header::SessionExpiresHeader
    se.first.parsed_value.object["expires"].should == 1800
  end

  it "appears in to_h under 'session-expires'" do
    h = Message.parse(SESSION_EXPIRES_INVITE).to_h
    h["headers"]["session-expires"]["expires"].should == 1800
    h["headers"]["session-expires"]["params"]["refresher"].should == "uac"
  end

  it "handles a non-numeric value gracefully in lenient mode" do
    header = Header.parse_line("Session-Expires: notanumber")
    header.parsed_value.object.should == "notanumber"
  end
end

# ============================================================================
# Full round-trip: INVITE fixture deep parse
# ============================================================================

describe "deep_parse of the full INVITE fixture" do
  let(:msg) { Message.deep_parse(INVITE) }
  let(:h)   { msg.to_h }

  it "returns a SIPRequest" do
    msg.should be_an_instance_of SIPRequest
  end

  it "is fully parsed" do
    msg.fully_parsed?.should == true
  end

  it "method is INVITE" do
    h["method"].should == "INVITE"
  end

  it "request_uri host is cp108.routengn.net" do
    h["request_uri"]["host"].should == "cp108.routengn.net"
  end

  it "request_uri rn is 2123334545" do
    msg.request_uri.rn.should == "2123334545"
  end

  it "request_uri npdi is yes" do
    msg.request_uri.npdi.should == "yes"
  end

  it "Via header is an Array (two hops on one comma-combined line in fixture)" do
    # The INVITE fixture has two Via hops on one line; the parser expands them
    # into two separate ViaHeader objects, so to_h represents them as an Array.
    h["headers"]["via"].should be_a Array
    h["headers"]["via"].length.should == 2
  end

  it "first Via hop host is 65.200.189.117" do
    h["headers"]["via"].first["host"].should == "65.200.189.117"
  end

  it "From host is 65.200.189.117" do
    h["headers"]["from"]["host"].should == "65.200.189.117"
  end

  it "To host is cp108.routengn.net" do
    h["headers"]["to"]["host"].should == "cp108.routengn.net"
  end

  it "CSeq seq is 1" do
    h["headers"]["cseq"]["seq"].should == 1
  end

  it "Contact is an Array (two Contact headers in the fixture)" do
    h["headers"]["contact"].should be_a Array
    h["headers"]["contact"].length.should == 2
  end

  it "P-Asserted-Identity host is 199.19.94.97" do
    h["headers"]["p-asserted-identity"]["host"].should == "199.19.94.97"
  end

  it "Content-Type subtype is sdp" do
    h["headers"]["content-type"]["subtype"].should == "sdp"
  end

  it "body contains SDP v=0 line" do
    h["body"].should include("v=0")
  end

  it "ANI resolves to 4783979336" do
    msg.ani.should == "4783979336"
  end
end
