require "spec_helper"

include RSIP::Message

describe "New typed SIP header classes" do
  def parsed_object(line)
    Header.parse_line(line).parsed_value.to_plain
  end

  describe "ReasonHeader" do
    it "parses Reason headers as typed headers" do
      header = Header.parse_line("Reason: SIP;cause=200;text=\"Normal call clearing\"")

      expect(header).to be_an_instance_of(Header::ReasonHeader)
      expect(header.default_name).to eq("Reason")
    end

    it "parses multiple reason entries" do
      expect(parsed_object("Reason: SIP;cause=200;text=\"Normal\", Q.850;cause=16;text=\"Terminated\"")).to eq([
        { "protocol" => "SIP", "cause" => 200, "text" => "Normal" },
        { "protocol" => "Q.850", "cause" => 16, "text" => "Terminated" }
      ])
    end

    it "parses unquoted text parameters" do
      expect(parsed_object("Reason: SIP;cause=486;text=Busy")).to eq([
        { "protocol" => "SIP", "cause" => 486, "text" => "Busy" }
      ])
    end
  end

  describe "PrivacyHeader" do
    it "parses Privacy headers as typed headers" do
      header = Header.parse_line("Privacy: id")

      expect(header).to be_an_instance_of(Header::PrivacyHeader)
      expect(header.default_name).to eq("Privacy")
    end

    # RFC 3323 Section 4.2: Privacy-hdr = "Privacy" HCOLON priv-value *(";" priv-value)
    it "tokenizes multiple privacy values on the semicolon separator" do
      expect(parsed_object("Privacy: id;header;session")).to eq(%w[id header session])
    end

    it "tolerates a comma separator as a sender error" do
      expect(parsed_object("Privacy: id, header, session")).to eq(%w[id header session])
    end

    it "strips surrounding whitespace from tokens" do
      expect(parsed_object("Privacy:  user ; critical ")).to eq(%w[user critical])
      expect(parsed_object("Privacy:  user , critical ")).to eq(%w[user critical])
    end
  end

  describe "ReplacesHeader" do
    it "parses Replaces headers as typed headers" do
      header = Header.parse_line("Replaces: call-1@example.com;to-tag=a;from-tag=b")

      expect(header).to be_an_instance_of(Header::ReplacesHeader)
      expect(header.default_name).to eq("Replaces")
    end

    it "parses call-id and tag parameters" do
      expect(parsed_object("Replaces: abc123@example.com;to-tag=to1;from-tag=from1")).to eq(
        "call_id" => "abc123@example.com",
        "to_tag" => "to1",
        "from_tag" => "from1",
        "early_only" => false
      )
    end

    it "parses the early-only flag" do
      expect(parsed_object("Replaces: abc123@example.com;to-tag=to1;from-tag=from1;early-only")).to eq(
        "call_id" => "abc123@example.com",
        "to_tag" => "to1",
        "from_tag" => "from1",
        "early_only" => true
      )
    end
  end

  describe "HistoryInfoHeader" do
    it "parses History-Info headers as typed headers" do
      header = Header.parse_line("History-Info: <sip:alice@example.com>;index=1")

      expect(header).to be_an_instance_of(Header::HistoryInfoHeader)
      expect(header.default_name).to eq("History-Info")
    end

    it "returns each history entry as a raw string" do
      expect(parsed_object("History-Info: <sip:alice@example.com>;index=1, <sip:bob@example.com>;index=1.1")).to eq([
        "<sip:alice@example.com>;index=1",
        "<sip:bob@example.com>;index=1.1"
      ])
    end

    it "preserves entry parameters" do
      expect(parsed_object("History-Info: <sip:carol@example.com>;index=1.2;rc=302")).to eq([
        "<sip:carol@example.com>;index=1.2;rc=302"
      ])
    end
  end

  describe "DiversionHeader" do
    it "parses Diversion headers as typed headers" do
      header = Header.parse_line("Diversion: <sip:alice@example.com>;reason=unconditional")

      expect(header).to be_an_instance_of(Header::DiversionHeader)
      expect(header.default_name).to eq("Diversion")
    end

    it "returns each diversion entry as a raw string" do
      expect(parsed_object("Diversion: <sip:alice@example.com>;reason=unconditional, <sip:bob@example.com>;reason=user-busy")).to eq([
        "<sip:alice@example.com>;reason=unconditional",
        "<sip:bob@example.com>;reason=user-busy"
      ])
    end

    it "preserves diversion parameters" do
      expect(parsed_object("Diversion: <sip:carol@example.com>;reason=no-answer;counter=2;privacy=full")).to eq([
        "<sip:carol@example.com>;reason=no-answer;counter=2;privacy=full"
      ])
    end
  end

  describe "ReferSubHeader" do
    it "parses Refer-Sub headers as typed headers" do
      header = Header.parse_line("Refer-Sub: true")

      expect(header).to be_an_instance_of(Header::ReferSubHeader)
      expect(header.default_name).to eq("Refer-Sub")
    end

    it "returns true when the header value is true" do
      expect(parsed_object("Refer-Sub: true")).to eq(true)
    end

    it "returns false when the header value is false with parameters" do
      expect(parsed_object("Refer-Sub: false;expires=0")).to eq(false)
    end
  end

  describe "EventHeader" do
    it "parses Event headers as typed headers" do
      header = Header.parse_line("Event: presence")

      expect(header).to be_an_instance_of(Header::EventHeader)
      expect(header.default_name).to eq("Event")
      expect(header.compact_name).to eq("o")
    end

    it "parses event type and parameters" do
      expect(parsed_object("Event: presence;id=abc123")).to eq(
        "event_type" => "presence",
        "params" => { "id" => "abc123" }
      )
    end

    it "supports the compact form" do
      header = Header.parse_line("o: dialog;id=sub-9")

      expect(header).to be_an_instance_of(Header::EventHeader)
      expect(header.parsed_value.to_plain).to eq(
        "event_type" => "dialog",
        "params" => { "id" => "sub-9" }
      )
    end
  end

  describe "SubscriptionStateHeader" do
    it "parses Subscription-State headers as typed headers" do
      header = Header.parse_line("Subscription-State: active")

      expect(header).to be_an_instance_of(Header::SubscriptionStateHeader)
      expect(header.default_name).to eq("Subscription-State")
    end

    it "parses state and numeric parameters" do
      expect(parsed_object("Subscription-State: active;expires=300")).to eq(
        "state" => "active",
        "reason" => nil,
        "expires" => 300,
        "retry_after" => nil,
        "params" => { "expires" => "300" }
      )
    end

    it "parses termination details" do
      expect(parsed_object("Subscription-State: terminated;reason=timeout;retry-after=60")).to eq(
        "state" => "terminated",
        "reason" => "timeout",
        "expires" => nil,
        "retry_after" => 60,
        "params" => { "reason" => "timeout", "retry-after" => "60" }
      )
    end
  end

  describe "SIPETagHeader" do
    it "parses SIP-ETag headers as typed headers" do
      header = Header.parse_line("SIP-ETag: abc123")

      expect(header).to be_an_instance_of(Header::SIPETagHeader)
      expect(header.default_name).to eq("SIP-ETag")
    end

    it "returns the stripped entity tag" do
      expect(parsed_object("SIP-ETag: abc123")).to eq("abc123")
    end

    it "strips surrounding whitespace" do
      expect(parsed_object("SIP-ETag:   etag-42   ")).to eq("etag-42")
    end
  end

  describe "SIPIfMatchHeader" do
    it "parses SIP-If-Match headers as typed headers" do
      header = Header.parse_line("SIP-If-Match: abc123")

      expect(header).to be_an_instance_of(Header::SIPIfMatchHeader)
      expect(header.default_name).to eq("SIP-If-Match")
    end

    it "returns the stripped entity tag" do
      expect(parsed_object("SIP-If-Match: abc123")).to eq("abc123")
    end

    it "strips surrounding whitespace" do
      expect(parsed_object("SIP-If-Match:   etag-99   ")).to eq("etag-99")
    end
  end

  describe "PathHeader" do
    it "parses Path headers as typed headers" do
      header = Header.parse_line("Path: <sip:proxy1.example.com;lr>")

      expect(header).to be_an_instance_of(Header::PathHeader)
      expect(header.default_name).to eq("Path")
    end

    it "parses comma-separated path URIs" do
      expect(parsed_object("Path: <sip:proxy1.example.com;lr>, <sip:proxy2.example.com;lr>")).to eq(
        ["sip:proxy1.example.com;lr", "sip:proxy2.example.com;lr"]
      )
    end

    it "returns empty array for empty value" do
      expect(parsed_object("Path: ")).to eq([])
    end
  end

  describe "ServiceRouteHeader" do
    it "parses Service-Route headers as typed headers" do
      header = Header.parse_line("Service-Route: <sip:registrar.example.com;lr>")

      expect(header).to be_an_instance_of(Header::ServiceRouteHeader)
      expect(header.default_name).to eq("Service-Route")
    end

    it "parses comma-separated service route URIs" do
      expect(parsed_object("Service-Route: <sip:proxy.example.com;lr>, <sip:registrar.example.com;lr>")).to eq(
        ["sip:proxy.example.com;lr", "sip:registrar.example.com;lr"]
      )
    end

    it "returns empty array for empty value" do
      expect(parsed_object("Service-Route: ")).to eq([])
    end
  end

  describe "AcceptContactHeader" do
    it "parses Accept-Contact headers as typed headers" do
      header = Header.parse_line("Accept-Contact: <sip:alice@example.com>;+audio;require")

      expect(header).to be_an_instance_of(Header::AcceptContactHeader)
      expect(header.default_name).to eq("Accept-Contact")
    end

    it "parses URI and feature tag parameters" do
      expect(parsed_object("Accept-Contact: <sip:alice@example.com>;+audio;require;explicit")).to eq([
        { "uri" => "sip:alice@example.com", "params" => { "+audio" => "true", "require" => "true", "explicit" => "true" } }
      ])
    end

    it "parses multiple accept-contact entries" do
      expect(parsed_object("Accept-Contact: <sip:alice@example.com>;+audio;require, <sip:bob@example.com>;+video")).to eq([
        { "uri" => "sip:alice@example.com", "params" => { "+audio" => "true", "require" => "true" } },
        { "uri" => "sip:bob@example.com", "params" => { "+video" => "true" } }
      ])
    end

    it "returns empty array for empty value" do
      expect(parsed_object("Accept-Contact: ")).to eq([])
    end
  end

  describe "RejectContactHeader" do
    it "parses Reject-Contact headers as typed headers" do
      header = Header.parse_line("Reject-Contact: <sip:spam@example.com>;+automata")

      expect(header).to be_an_instance_of(Header::RejectContactHeader)
      expect(header.default_name).to eq("Reject-Contact")
    end

    it "parses URI and feature tag parameters" do
      expect(parsed_object("Reject-Contact: <sip:spam@example.com>;+automata;explicit")).to eq([
        { "uri" => "sip:spam@example.com", "params" => { "+automata" => "true", "explicit" => "true" } }
      ])
    end

    it "returns empty array for empty value" do
      expect(parsed_object("Reject-Contact: ")).to eq([])
    end
  end

  describe "RequestDispositionHeader" do
    it "parses Request-Disposition headers as typed headers" do
      header = Header.parse_line("Request-Disposition: proxy")

      expect(header).to be_an_instance_of(Header::RequestDispositionHeader)
      expect(header.default_name).to eq("Request-Disposition")
    end

    it "splits space-separated disposition tokens" do
      expect(parsed_object("Request-Disposition: proxy fork sequential redirect")).to eq(
        %w[proxy fork sequential redirect]
      )
    end

    it "returns empty array for empty value" do
      expect(parsed_object("Request-Disposition: ")).to eq([])
    end
  end

  describe "ResourcePriorityHeader" do
    it "parses Resource-Priority headers as typed headers" do
      header = Header.parse_line("Resource-Priority: emergency.1")

      expect(header).to be_an_instance_of(Header::ResourcePriorityHeader)
      expect(header.default_name).to eq("Resource-Priority")
    end

    it "tokenizes comma-separated namespace.priority tokens" do
      expect(parsed_object("Resource-Priority: emergency.1, priority.1, routine.4")).to eq(
        %w[emergency.1 priority.1 routine.4]
      )
    end

    it "returns empty array for empty value" do
      expect(parsed_object("Resource-Priority: ")).to eq([])
    end
  end

  describe "SecurityClientHeader" do
    it "parses Security-Client headers as typed headers" do
      header = Header.parse_line("Security-Client: tls")

      expect(header).to be_an_instance_of(Header::SecurityClientHeader)
      expect(header.default_name).to eq("Security-Client")
    end

    it "parses mechanism with parameters" do
      expect(parsed_object("Security-Client: tls;digest-algorithm=sha-256")).to eq([
        { "mechanism" => "tls", "params" => { "digest-algorithm" => "sha-256" } }
      ])
    end

    it "parses multiple security mechanism entries" do
      expect(parsed_object("Security-Client: tls;digest-algorithm=sha-256, ipsec-ike;alg=hmac-sha-1")).to eq([
        { "mechanism" => "tls", "params" => { "digest-algorithm" => "sha-256" } },
        { "mechanism" => "ipsec-ike", "params" => { "alg" => "hmac-sha-1" } }
      ])
    end

    it "returns empty array for empty value" do
      expect(parsed_object("Security-Client: ")).to eq([])
    end
  end

  describe "SecurityServerHeader" do
    it "parses Security-Server headers as typed headers" do
      header = Header.parse_line("Security-Server: tls")

      expect(header).to be_an_instance_of(Header::SecurityServerHeader)
      expect(header.default_name).to eq("Security-Server")
    end

    it "parses mechanism with parameters" do
      expect(parsed_object("Security-Server: ipsec-ike;alg=hmac-sha-1")).to eq([
        { "mechanism" => "ipsec-ike", "params" => { "alg" => "hmac-sha-1" } }
      ])
    end

    it "returns empty array for empty value" do
      expect(parsed_object("Security-Server: ")).to eq([])
    end
  end

  describe "SecurityVerifyHeader" do
    it "parses Security-Verify headers as typed headers" do
      header = Header.parse_line("Security-Verify: tls")

      expect(header).to be_an_instance_of(Header::SecurityVerifyHeader)
      expect(header.default_name).to eq("Security-Verify")
    end

    it "parses mechanism with parameters" do
      expect(parsed_object("Security-Verify: tls;digest-algorithm=sha-256")).to eq([
        { "mechanism" => "tls", "params" => { "digest-algorithm" => "sha-256" } }
      ])
    end

    it "returns empty array for empty value" do
      expect(parsed_object("Security-Verify: ")).to eq([])
    end

  end
  describe "SIPURI feature tags" do
    it "returns feature tags from URI params with + prefix" do
      uri = Parser.parse_uri("sip:alice@example.com;+audio;+video;+automata")

      expect(uri.feature_tags).to include(:"+audio", :"+video", :"+automata")
    end

    it "returns empty array when no feature tags are present" do
      uri = Parser.parse_uri("sip:bob@example.com;transport=udp")

      expect(uri.feature_tags).to eq([])
    end

    it "checks feature tag presence with feature_tag?" do
      uri = Parser.parse_uri("sip:alice@example.com;+audio;+video")

      expect(uri.feature_tag?(:audio)).to be true
      expect(uri.feature_tag?(:video)).to be true
      expect(uri.feature_tag?(:automata)).to be false
    end

    it "accepts feature tag name with leading +" do
      uri = Parser.parse_uri("sip:alice@example.com;+audio")

      expect(uri.feature_tag?("+audio")).to be true
    end
  end

  describe "Contact header feature tag preservation" do
    it "preserves +params on Contact URIs through SIPURI" do
      contact = Header.parse_line("Contact: <sip:alice@example.com>;+audio;+video")
      uri = contact.parsed_value.object.first

      expect(uri).to be_a(RSIP::Message::SIPURI)
      expect(uri.feature_tags).to include(:"+audio")
    end
  end
end
