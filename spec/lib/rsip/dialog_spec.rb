require "spec_helper"

describe RSIP::Dialog do
  # ===== Fixtures =====

  let(:invite_request) do
    RSIP::Message.parse(
      "INVITE sip:callee@example.com SIP/2.0\r\n" \
      "Call-ID: dialog-call-1@uac.example.com\r\n" \
      "From: \"Caller\" <sip:caller@uac.example.com>;tag=uac-tag-abc\r\n" \
      "To: <sip:callee@example.com>\r\n" \
      "CSeq: 1 INVITE\r\n" \
      "Contact: <sip:caller@192.168.1.1:5060>\r\n" \
      "Via: SIP/2.0/UDP 192.168.1.1:5060;branch=z9hG4bKtest\r\n" \
      "Content-Length: 0\r\n" \
      "\r\n"
    )
  end

  let(:provisional_response) do
    RSIP::Message.parse(
      "SIP/2.0 183 Session Progress\r\n" \
      "Call-ID: dialog-call-1@uac.example.com\r\n" \
      "From: \"Caller\" <sip:caller@uac.example.com>;tag=uac-tag-abc\r\n" \
      "To: <sip:callee@example.com>;tag=uas-tag-xyz\r\n" \
      "CSeq: 1 INVITE\r\n" \
      "Contact: <sip:callee@192.168.1.2:5060>\r\n" \
      "Via: SIP/2.0/UDP 192.168.1.1:5060;branch=z9hG4bKtest\r\n" \
      "Content-Length: 0\r\n" \
      "\r\n"
    )
  end

  let(:ok_response) do
    RSIP::Message.parse(
      "SIP/2.0 200 OK\r\n" \
      "Call-ID: dialog-call-1@uac.example.com\r\n" \
      "From: \"Caller\" <sip:caller@uac.example.com>;tag=uac-tag-abc\r\n" \
      "To: <sip:callee@example.com>;tag=uas-tag-xyz\r\n" \
      "CSeq: 1 INVITE\r\n" \
      "Contact: <sip:callee@192.168.1.2:5060>\r\n" \
      "Via: SIP/2.0/UDP 192.168.1.1:5060;branch=z9hG4bKtest\r\n" \
      "Content-Length: 0\r\n" \
      "\r\n"
    )
  end

  let(:invite_with_record_routes) do
    RSIP::Message.parse(
      "INVITE sip:callee@example.com SIP/2.0\r\n" \
      "Record-Route: <sip:proxy1.example.com;lr>\r\n" \
      "Record-Route: <sip:proxy2.example.com;lr>\r\n" \
      "Call-ID: dialog-rr@uac.example.com\r\n" \
      "From: <sip:caller@uac.example.com>;tag=uac-rr-tag\r\n" \
      "To: <sip:callee@example.com>\r\n" \
      "CSeq: 1 INVITE\r\n" \
      "Contact: <sip:caller@192.168.1.1:5060>\r\n" \
      "Via: SIP/2.0/UDP 192.168.1.1:5060;branch=z9hG4bKtest\r\n" \
      "Content-Length: 0\r\n" \
      "\r\n"
    )
  end

  let(:ok_with_record_routes) do
    RSIP::Message.parse(
      "SIP/2.0 200 OK\r\n" \
      "Record-Route: <sip:proxy1.example.com;lr>\r\n" \
      "Record-Route: <sip:proxy2.example.com;lr>\r\n" \
      "Call-ID: dialog-rr@uac.example.com\r\n" \
      "From: <sip:caller@uac.example.com>;tag=uac-rr-tag\r\n" \
      "To: <sip:callee@example.com>;tag=uas-rr-tag\r\n" \
      "CSeq: 1 INVITE\r\n" \
      "Contact: <sip:callee@192.168.1.2:5060>\r\n" \
      "Via: SIP/2.0/UDP 192.168.1.1:5060;branch=z9hG4bKtest\r\n" \
      "Content-Length: 0\r\n" \
      "\r\n"
    )
  end

  # ===== Dialog creation =====

  describe ".from_uac" do
    context "with a provisional 1xx response" do
      subject { RSIP::Dialog.from_uac(invite_request, provisional_response) }

      it "sets state to :early" do
        subject.state.should == :early
      end

      it "extracts the call_id from the request" do
        subject.call_id.should == "dialog-call-1@uac.example.com"
      end

      it "sets local_tag from the From header of the request" do
        subject.local_tag.should == "uac-tag-abc"
      end

      it "sets remote_tag from the To header of the response" do
        subject.remote_tag.should == "uas-tag-xyz"
      end

      it "sets local_cseq from the request CSeq" do
        subject.local_cseq.should == 1
      end

      it "leaves remote_cseq nil" do
        subject.remote_cseq.should be_nil
      end

      it "sets remote_target from the Contact URI of the response" do
        subject.remote_target.should be_an_instance_of(RSIP::Message::SIPURI)
        subject.remote_target.host.should == "192.168.1.2"
      end

      it "returns an empty route set when no Record-Route headers are present" do
        subject.route_set.should be_empty
      end
    end

    context "with a 200 OK response" do
      subject { RSIP::Dialog.from_uac(invite_request, ok_response) }

      it "sets state to :confirmed" do
        subject.state.should == :confirmed
      end

      it "populates the correct dialog ID" do
        subject.id.should == "dialog-call-1@uac.example.com:uac-tag-abc:uas-tag-xyz"
      end
    end

    context "with Record-Route headers in the response" do
      subject { RSIP::Dialog.from_uac(invite_with_record_routes, ok_with_record_routes) }

      it "sets the route set from the response Record-Route headers, reversed" do
        subject.route_set.length.should == 2
        # In-order response RR: proxy1, proxy2 => reversed => proxy2, proxy1
        subject.route_set.first.full.should include("proxy2")
        subject.route_set.last.full.should include("proxy1")
      end
    end
  end

  describe ".from_uas" do
    subject { RSIP::Dialog.from_uas(invite_request, :local_tag => "uas-local-tag") }

    it "sets state to :early" do
      subject.state.should == :early
    end

    it "extracts the call_id from the request" do
      subject.call_id.should == "dialog-call-1@uac.example.com"
    end

    it "sets local_tag to the supplied local_tag argument" do
      subject.local_tag.should == "uas-local-tag"
    end

    it "sets remote_tag from the From header of the request" do
      subject.remote_tag.should == "uac-tag-abc"
    end

    it "sets remote_cseq from the request CSeq" do
      subject.remote_cseq.should == 1
    end

    it "leaves local_cseq nil" do
      subject.local_cseq.should be_nil
    end

    it "sets remote_target from the Contact URI of the request" do
      subject.remote_target.should be_an_instance_of(RSIP::Message::SIPURI)
    end

    context "with Record-Route headers in the request" do
      subject { RSIP::Dialog.from_uas(invite_with_record_routes, :local_tag => "uas-rr-local") }

      it "sets the route set from the request Record-Route headers in order" do
        subject.route_set.length.should == 2
        subject.route_set.first.full.should include("proxy1")
        subject.route_set.last.full.should include("proxy2")
      end
    end
  end

  # ===== Dialog ID =====

  describe "#id" do
    it "combines call_id, local_tag, and remote_tag with colons" do
      dialog = RSIP::Dialog.from_uac(invite_request, ok_response)
      dialog.id.should == "dialog-call-1@uac.example.com:uac-tag-abc:uas-tag-xyz"
    end
  end

  # ===== State predicates =====

  describe "state predicates" do
    it "early? is true in :early state" do
      dialog = RSIP::Dialog.from_uac(invite_request, provisional_response)
      dialog.early?.should be_truthy
      dialog.confirmed?.should be_falsy
      dialog.terminated?.should be_falsy
    end

    it "confirmed? is true in :confirmed state" do
      dialog = RSIP::Dialog.from_uac(invite_request, ok_response)
      dialog.confirmed?.should be_truthy
      dialog.early?.should be_falsy
    end

    it "terminated? is true after terminate!" do
      dialog = RSIP::Dialog.from_uac(invite_request, ok_response)
      dialog.terminate!
      dialog.terminated?.should be_truthy
    end
  end

  # ===== State transitions =====

  describe "#confirm!" do
    it "transitions from :early to :confirmed" do
      dialog = RSIP::Dialog.from_uac(invite_request, provisional_response)
      dialog.confirm!
      dialog.state.should == :confirmed
    end

    it "returns self" do
      dialog = RSIP::Dialog.from_uac(invite_request, provisional_response)
      dialog.confirm!.should equal(dialog)
    end

    it "raises SIPError when dialog is not :early" do
      dialog = RSIP::Dialog.from_uac(invite_request, ok_response)
      lambda { dialog.confirm! }.should raise_error(RSIP::SIPError, /Cannot confirm/)
    end
  end

  describe "#terminate!" do
    it "transitions a confirmed dialog to :terminated" do
      dialog = RSIP::Dialog.from_uac(invite_request, ok_response)
      dialog.terminate!
      dialog.state.should == :terminated
    end

    it "transitions an early dialog to :terminated" do
      dialog = RSIP::Dialog.from_uac(invite_request, provisional_response)
      dialog.terminate!
      dialog.state.should == :terminated
    end

    it "returns self" do
      dialog = RSIP::Dialog.from_uac(invite_request, ok_response)
      dialog.terminate!.should equal(dialog)
    end

    it "raises SIPError when dialog is already :terminated" do
      dialog = RSIP::Dialog.from_uac(invite_request, ok_response)
      dialog.terminate!
      lambda { dialog.terminate! }.should raise_error(RSIP::SIPError, /already terminated/)
    end
  end

  # ===== validate_in_dialog_request =====

  describe "#validate_in_dialog_request" do
    let(:dialog) { RSIP::Dialog.from_uas(invite_request, :local_tag => "uas-local-tag") }

    let(:valid_bye) do
      RSIP::Message.parse(
        "BYE sip:caller@uac.example.com SIP/2.0\r\n" \
        "Call-ID: dialog-call-1@uac.example.com\r\n" \
        "From: \"Caller\" <sip:caller@uac.example.com>;tag=uac-tag-abc\r\n" \
        "To: <sip:callee@example.com>;tag=uas-local-tag\r\n" \
        "CSeq: 2 BYE\r\n" \
        "Via: SIP/2.0/UDP 192.168.1.1:5060;branch=z9hG4bKtest2\r\n" \
        "Content-Length: 0\r\n" \
        "\r\n"
      )
    end

    it "returns true for a valid in-dialog request" do
      dialog.validate_in_dialog_request(valid_bye).should == true
    end

    it "updates remote_cseq after a valid request" do
      dialog.validate_in_dialog_request(valid_bye)
      dialog.remote_cseq.should == 2
    end

    it "raises SIPParserError when Call-ID does not match" do
      bad_call_id = RSIP::Message.parse(
        "BYE sip:caller@uac.example.com SIP/2.0\r\n" \
        "Call-ID: wrong-call-id@example.com\r\n" \
        "From: <sip:caller@uac.example.com>;tag=uac-tag-abc\r\n" \
        "To: <sip:callee@example.com>;tag=uas-local-tag\r\n" \
        "CSeq: 2 BYE\r\n" \
        "Via: SIP/2.0/UDP 192.168.1.1:5060;branch=z9hG4bKtest2\r\n" \
        "Content-Length: 0\r\n" \
        "\r\n"
      )
      lambda { dialog.validate_in_dialog_request(bad_call_id) }
        .should raise_error(RSIP::SIPParserError, /Call-ID mismatch/)
    end

    it "raises SIPParserError when From tag does not match remote_tag" do
      bad_from = RSIP::Message.parse(
        "BYE sip:caller@uac.example.com SIP/2.0\r\n" \
        "Call-ID: dialog-call-1@uac.example.com\r\n" \
        "From: <sip:caller@uac.example.com>;tag=wrong-tag\r\n" \
        "To: <sip:callee@example.com>;tag=uas-local-tag\r\n" \
        "CSeq: 2 BYE\r\n" \
        "Via: SIP/2.0/UDP 192.168.1.1:5060;branch=z9hG4bKtest2\r\n" \
        "Content-Length: 0\r\n" \
        "\r\n"
      )
      lambda { dialog.validate_in_dialog_request(bad_from) }
        .should raise_error(RSIP::SIPParserError, /From tag mismatch/)
    end

    it "raises SIPParserError when To tag does not match local_tag" do
      bad_to = RSIP::Message.parse(
        "BYE sip:caller@uac.example.com SIP/2.0\r\n" \
        "Call-ID: dialog-call-1@uac.example.com\r\n" \
        "From: <sip:caller@uac.example.com>;tag=uac-tag-abc\r\n" \
        "To: <sip:callee@example.com>;tag=wrong-local-tag\r\n" \
        "CSeq: 2 BYE\r\n" \
        "Via: SIP/2.0/UDP 192.168.1.1:5060;branch=z9hG4bKtest2\r\n" \
        "Content-Length: 0\r\n" \
        "\r\n"
      )
      lambda { dialog.validate_in_dialog_request(bad_to) }
        .should raise_error(RSIP::SIPParserError, /To tag mismatch/)
    end

    it "raises SIPParserError when CSeq is not greater than last remote_cseq" do
      dialog.validate_in_dialog_request(valid_bye)

      stale_bye = RSIP::Message.parse(
        "BYE sip:caller@uac.example.com SIP/2.0\r\n" \
        "Call-ID: dialog-call-1@uac.example.com\r\n" \
        "From: \"Caller\" <sip:caller@uac.example.com>;tag=uac-tag-abc\r\n" \
        "To: <sip:callee@example.com>;tag=uas-local-tag\r\n" \
        "CSeq: 2 BYE\r\n" \
        "Via: SIP/2.0/UDP 192.168.1.1:5060;branch=z9hG4bKtest3\r\n" \
        "Content-Length: 0\r\n" \
        "\r\n"
      )
      lambda { dialog.validate_in_dialog_request(stale_bye) }
        .should raise_error(RSIP::SIPParserError, /CSeq out of order/)
    end

    it "raises SIPError when dialog is terminated" do
      dialog.terminate!
      lambda { dialog.validate_in_dialog_request(valid_bye) }
        .should raise_error(RSIP::SIPError, /Dialog is terminated/)
    end

    it "does not increment CSeq for ACK" do
      ack = RSIP::Message.parse(
        "ACK sip:callee@example.com SIP/2.0\r\n" \
        "Call-ID: dialog-call-1@uac.example.com\r\n" \
        "From: \"Caller\" <sip:caller@uac.example.com>;tag=uac-tag-abc\r\n" \
        "To: <sip:callee@example.com>;tag=uas-local-tag\r\n" \
        "CSeq: 1 ACK\r\n" \
        "Via: SIP/2.0/UDP 192.168.1.1:5060;branch=z9hG4bKtest4\r\n" \
        "Content-Length: 0\r\n" \
        "\r\n"
      )
      initial_cseq = dialog.remote_cseq
      dialog.validate_in_dialog_request(ack).should == true
      dialog.remote_cseq.should == initial_cseq
    end

    it "does not increment CSeq for CANCEL" do
      cancel = RSIP::Message.parse(
        "CANCEL sip:callee@example.com SIP/2.0\r\n" \
        "Call-ID: dialog-call-1@uac.example.com\r\n" \
        "From: \"Caller\" <sip:caller@uac.example.com>;tag=uac-tag-abc\r\n" \
        "To: <sip:callee@example.com>;tag=uas-local-tag\r\n" \
        "CSeq: 1 CANCEL\r\n" \
        "Via: SIP/2.0/UDP 192.168.1.1:5060;branch=z9hG4bKtest5\r\n" \
        "Content-Length: 0\r\n" \
        "\r\n"
      )
      initial_cseq = dialog.remote_cseq
      dialog.validate_in_dialog_request(cancel).should == true
      dialog.remote_cseq.should == initial_cseq
    end
  end

  # ===== route_request =====

  describe "#route_request" do
    let(:any_request) { invite_request }

    context "with an empty route set and a remote target" do
      subject { RSIP::Dialog.from_uac(invite_request, ok_response) }

      it "returns the remote_target as request_uri" do
        result = subject.route_request(any_request)
        result[:request_uri].should == subject.remote_target
      end

      it "returns an empty route_set" do
        result = subject.route_request(any_request)
        result[:route_set].should be_empty
      end
    end

    context "with loose-routed route set (lr parameter present)" do
      subject { RSIP::Dialog.from_uac(invite_with_record_routes, ok_with_record_routes) }

      it "returns the remote_target as request_uri" do
        result = subject.route_request(any_request)
        result[:request_uri].should == subject.remote_target
      end

      it "returns the full route set as Route headers" do
        result = subject.route_request(any_request)
        result[:route_set].length.should == 2
      end
    end

    context "with a strict-routed route set (no lr parameter)" do
      let(:strict_request) do
        RSIP::Message.parse(
          "INVITE sip:callee@example.com SIP/2.0\r\n" \
          "Record-Route: <sip:strict-proxy.example.com>\r\n" \
          "Call-ID: dialog-strict@uac.example.com\r\n" \
          "From: <sip:caller@uac.example.com>;tag=strict-uac-tag\r\n" \
          "To: <sip:callee@example.com>\r\n" \
          "CSeq: 1 INVITE\r\n" \
          "Contact: <sip:caller@192.168.1.1:5060>\r\n" \
          "Via: SIP/2.0/UDP 192.168.1.1:5060;branch=z9hG4bKtest\r\n" \
          "Content-Length: 0\r\n" \
          "\r\n"
        )
      end

      let(:strict_ok) do
        RSIP::Message.parse(
          "SIP/2.0 200 OK\r\n" \
          "Record-Route: <sip:strict-proxy.example.com>\r\n" \
          "Call-ID: dialog-strict@uac.example.com\r\n" \
          "From: <sip:caller@uac.example.com>;tag=strict-uac-tag\r\n" \
          "To: <sip:callee@example.com>;tag=strict-uas-tag\r\n" \
          "CSeq: 1 INVITE\r\n" \
          "Contact: <sip:callee@192.168.1.2:5060>\r\n" \
          "Via: SIP/2.0/UDP 192.168.1.1:5060;branch=z9hG4bKtest\r\n" \
          "Content-Length: 0\r\n" \
          "\r\n"
        )
      end

      subject { RSIP::Dialog.from_uac(strict_request, strict_ok) }

      it "uses the first route entry as the request_uri" do
        result = subject.route_request(any_request)
        result[:request_uri].should be_an_instance_of(RSIP::Message::SIPURI)
      end

      it "appends the remote_target to the remaining route entries" do
        result = subject.route_request(any_request)
        # route_set was [strict-proxy], after strict routing: request_uri=proxy, route=[remote_target]
        result[:route_set].last.should == subject.remote_target
      end
    end

    it "raises SIPError when dialog is terminated" do
      dialog = RSIP::Dialog.from_uac(invite_request, ok_response)
      dialog.terminate!
      lambda { dialog.route_request(any_request) }
        .should raise_error(RSIP::SIPError, /Dialog is terminated/)
    end
  end

  # ===== Extraction helpers =====

  describe "._extract_tag" do
    it "extracts the tag from a From header with display name" do
      tag = RSIP::Dialog._extract_tag(invite_request, "from")
      tag.should == "uac-tag-abc"
    end

    it "returns nil when no tag is present" do
      tag = RSIP::Dialog._extract_tag(invite_request, "to")
      tag.should be_nil
    end

    it "extracts the tag from a To header in a response" do
      tag = RSIP::Dialog._extract_tag(ok_response, "to")
      tag.should == "uas-tag-xyz"
    end
  end

  describe "._extract_call_id" do
    it "returns the Call-ID value string" do
      RSIP::Dialog._extract_call_id(invite_request).should == "dialog-call-1@uac.example.com"
    end
  end

  describe "._extract_cseq_seq" do
    it "returns the CSeq sequence number as an integer" do
      RSIP::Dialog._extract_cseq_seq(invite_request).should == 1
    end
  end

  describe "._extract_record_routes" do
    it "returns an empty array when no Record-Route headers are present" do
      RSIP::Dialog._extract_record_routes(invite_request).should be_empty
    end

    it "returns an array of SIPURI objects for each Record-Route entry" do
      routes = RSIP::Dialog._extract_record_routes(invite_with_record_routes)
      routes.length.should == 2
      routes.each { |r| r.should be_an_instance_of(RSIP::Message::SIPURI) }
    end
  end

  describe "._extract_contact_uri" do
    it "returns the first Contact URI as a SIPURI" do
      uri = RSIP::Dialog._extract_contact_uri(invite_request)
      uri.should be_an_instance_of(RSIP::Message::SIPURI)
    end

    it "returns nil when no Contact header is present" do
      no_contact = RSIP::Message.parse(
        "BYE sip:callee@example.com SIP/2.0\r\n" \
        "Call-ID: abc@example.com\r\n" \
        "From: <sip:caller@example.com>;tag=t1\r\n" \
        "To: <sip:callee@example.com>;tag=t2\r\n" \
        "CSeq: 2 BYE\r\n" \
        "Via: SIP/2.0/UDP 192.168.1.1:5060;branch=z9hG4bKtest\r\n" \
        "Content-Length: 0\r\n" \
        "\r\n"
      )
      RSIP::Dialog._extract_contact_uri(no_contact).should be_nil
    end
  end

  # ===== STATES constant =====

  describe "STATES" do
    it "contains :early, :confirmed, and :terminated" do
      RSIP::Dialog::STATES.should include(:early, :confirmed, :terminated)
    end
  end

  # ===== Invalid construction =====

  describe "invalid state" do
    it "raises SIPError for an unknown state" do
      lambda do
        RSIP::Dialog.new(
          :call_id       => "abc@example.com",
          :local_tag     => "lt",
          :remote_tag    => "rt",
          :state         => :invalid,
          :local_cseq    => 1,
          :remote_cseq   => nil,
          :route_set     => [],
          :remote_target => nil
        )
      end.should raise_error(RSIP::SIPError, /Invalid dialog state/)
    end
  end

  # ---------------------------------------------------------------------------
  # RFC 4028 Session Timer
  # ---------------------------------------------------------------------------

  describe "session timer (RFC 4028)" do
    let(:response_with_session_expires) do
      raw = "SIP/2.0 200 OK\r\n" \
            "From: <sip:alice@example.com>;tag=abc\r\n" \
            "To: <sip:bob@example.com>;tag=def\r\n" \
            "Call-ID: session-timer-test@example.com\r\n" \
            "CSeq: 1 INVITE\r\n" \
            "Contact: <sip:bob@pc.example.com>\r\n" \
            "Session-Expires: 1800;refresher=uac\r\n" \
            "Content-Length: 0\r\n\r\n"
      RSIP::Message.parse(raw)
    end

    let(:invite) do
      raw = "INVITE sip:bob@example.com SIP/2.0\r\n" \
            "From: <sip:alice@example.com>;tag=abc\r\n" \
            "To: <sip:bob@example.com>\r\n" \
            "Call-ID: session-timer-test@example.com\r\n" \
            "CSeq: 1 INVITE\r\n" \
            "Max-Forwards: 70\r\n" \
            "Content-Length: 0\r\n\r\n"
      RSIP::Message.parse(raw)
    end

    describe "#negotiate_session_timer" do
      it "extracts expires and refresher from Session-Expires header" do
        dialog = RSIP::Dialog.from_uac(invite, response_with_session_expires)
        result = dialog.negotiate_session_timer(response_with_session_expires)
        expect(result).to eq(1800)
        expect(dialog.session_expires).to eq(1800)
        expect(dialog.refresher).to eq(:uac)
      end

      it "returns nil when message has no Session-Expires header" do
        dialog = RSIP::Dialog.from_uac(invite, response_with_session_expires)
        result = dialog.negotiate_session_timer(invite)
        expect(result).to be_nil
        expect(dialog.session_timer_active?).to be(false)
      end

      it "applies Min-SE floor when present and higher than Session-Expires" do
        raw = "SIP/2.0 200 OK\r\n" \
              "From: <sip:alice@example.com>;tag=abc\r\n" \
              "To: <sip:bob@example.com>;tag=def\r\n" \
              "Call-ID: min-se-test@example.com\r\n" \
              "CSeq: 1 INVITE\r\n" \
              "Contact: <sip:bob@pc.example.com>\r\n" \
              "Session-Expires: 600\r\n" \
              "Min-SE: 1200\r\n" \
              "Content-Length: 0\r\n\r\n"
        resp = RSIP::Message.parse(raw)
        dialog = RSIP::Dialog.from_uac(invite, resp)
        result = dialog.negotiate_session_timer(resp)
        expect(result).to eq(1200)
      end

      it "enforces minimum 90 seconds" do
        raw = "SIP/2.0 200 OK\r\n" \
              "From: <sip:alice@example.com>;tag=abc\r\n" \
              "To: <sip:bob@example.com>;tag=def\r\n" \
              "Call-ID: min-90-test@example.com\r\n" \
              "CSeq: 1 INVITE\r\n" \
              "Contact: <sip:bob@pc.example.com>\r\n" \
              "Session-Expires: 30\r\n" \
              "Content-Length: 0\r\n\r\n"
        resp = RSIP::Message.parse(raw)
        dialog = RSIP::Dialog.from_uac(invite, resp)
        result = dialog.negotiate_session_timer(resp)
        expect(result).to eq(90)
      end

      it "parses refresher=uas" do
        raw = "SIP/2.0 200 OK\r\n" \
              "From: <sip:alice@example.com>;tag=abc\r\n" \
              "To: <sip:bob@example.com>;tag=def\r\n" \
              "Call-ID: refresher-test@example.com\r\n" \
              "CSeq: 1 INVITE\r\n" \
              "Contact: <sip:bob@pc.example.com>\r\n" \
              "Session-Expires: 1800;refresher=uas\r\n" \
              "Content-Length: 0\r\n\r\n"
        resp = RSIP::Message.parse(raw)
        dialog = RSIP::Dialog.from_uac(invite, resp)
        dialog.negotiate_session_timer(resp)
        expect(dialog.refresher).to eq(:uas)
      end
    end

    describe "#session_timer_refresh_interval" do
      it "returns half the session expires (rounded up)" do
        dialog = RSIP::Dialog.from_uac(invite, response_with_session_expires)
        dialog.negotiate_session_timer(response_with_session_expires)
        expect(dialog.session_timer_refresh_interval).to eq(900)
      end

      it "returns nil when no session timer is active" do
        dialog = RSIP::Dialog.from_uac(invite, response_with_session_expires)
        expect(dialog.session_timer_refresh_interval).to be_nil
      end

      it "returns at least 1 second (Session-Expires below 90 is clamped to 90)" do
        raw = "SIP/2.0 200 OK\r\n" \
              "From: <sip:alice@example.com>;tag=abc\r\n" \
              "To: <sip:bob@example.com>;tag=def\r\n" \
              "Call-ID: min-1-test@example.com\r\n" \
              "CSeq: 1 INVITE\r\n" \
              "Contact: <sip:bob@pc.example.com>\r\n" \
              "Session-Expires: 1;refresher=uac\r\n" \
              "Content-Length: 0\r\n\r\n"
        resp = RSIP::Message.parse(raw)
        dialog = RSIP::Dialog.from_uac(invite, resp)
        dialog.negotiate_session_timer(resp)
        # Session-Expires 1 is clamped to 90 minimum, so refresh interval = 45
        expect(dialog.session_timer_refresh_interval).to eq(45)
      end
    end

    describe "#refresh_due?" do
      it "returns true when elapsed time exceeds refresh deadline" do
        dialog = RSIP::Dialog.from_uac(invite, response_with_session_expires)
        dialog.negotiate_session_timer(response_with_session_expires)
        # 1800 session, 900 refresh interval, so refresh due at 1800-900 = 900s
        expect(dialog.refresh_due?(1000, 0)).to be(true)
      end

      it "returns false when not yet due" do
        dialog = RSIP::Dialog.from_uac(invite, response_with_session_expires)
        dialog.negotiate_session_timer(response_with_session_expires)
        expect(dialog.refresh_due?(500, 0)).to be(false)
      end

      it "returns false when no session timer is active" do
        dialog = RSIP::Dialog.from_uac(invite, response_with_session_expires)
        expect(dialog.refresh_due?(1000, 0)).to be(false)
      end
    end

    describe "#session_timer_active?" do
      it "returns true after negotiation" do
        dialog = RSIP::Dialog.from_uac(invite, response_with_session_expires)
        dialog.negotiate_session_timer(response_with_session_expires)
        expect(dialog.session_timer_active?).to be(true)
      end

      it "returns false before negotiation" do
        dialog = RSIP::Dialog.from_uac(invite, response_with_session_expires)
        expect(dialog.session_timer_active?).to be(false)
      end
    end
  end

  # -----------------------------------------------------------------------
  # to_h / from_h round-trip
  # -----------------------------------------------------------------------

  describe "#to_h" do
    it "returns a Hash with String keys" do
      dialog = described_class.from_uac(invite_request, ok_response)
      expect(dialog.to_h.keys).to all(be_a(String))
    end

    it "includes version 1" do
      dialog = described_class.from_uac(invite_request, ok_response)
      expect(dialog.to_h["version"]).to eq(1)
    end

    it "serializes route_set as an Array of Hashes" do
      dialog = described_class.from_uac(invite_request, ok_response)
      expect(dialog.to_h["route_set"]).to all(be_a(Hash))
    end

    it "serializes URIs as Hashes via to_h" do
      dialog = described_class.from_uac(invite_request, ok_response)
      expect(dialog.to_h["remote_target"]).to be_a(Hash)
      expect(dialog.to_h["local_uri"]).to be_a(Hash)
      expect(dialog.to_h["remote_uri"]).to be_a(Hash)
    end

    it "round-trips through from_h" do
      invite = RSIP::Message.parse(
        "INVITE sip:b@example.com SIP/2.0\r\n" \
        "Call-ID: roundtrip@uac.test\r\n" \
        "From: <sip:a@uac.test>;tag=from-tag\r\n" \
        "To: <sip:b@example.com>\r\n" \
        "CSeq: 1 INVITE\r\n" \
        "Contact: <sip:a@192.168.1.1>\r\n" \
        "Record-Route: <sip:p1.example.com;lr>\r\n" \
        "Via: SIP/2.0/UDP 192.168.1.1;branch=z9hG4bKxx\r\n" \
        "Content-Length: 0\r\n" \
        "\r\n"
      )
      resp = RSIP::Message.parse(
        "SIP/2.0 200 OK\r\n" \
        "Call-ID: roundtrip@uac.test\r\n" \
        "From: <sip:a@uac.test>;tag=from-tag\r\n" \
        "To: <sip:b@example.com>;tag=to-tag\r\n" \
        "CSeq: 1 INVITE\r\n" \
        "Contact: <sip:b@192.168.1.2>\r\n" \
        "Record-Route: <sip:p1.example.com;lr>\r\n" \
        "Via: SIP/2.0/UDP 192.168.1.1;branch=z9hG4bKxx\r\n" \
        "Content-Length: 0\r\n" \
        "\r\n"
      )

      original = described_class.from_uac(invite, resp)
      restored = described_class.from_h(original.to_h)
      expect(restored.call_id).to eq(original.call_id)
      expect(restored.local_tag).to eq(original.local_tag)
      expect(restored.remote_tag).to eq(original.remote_tag)
      expect(restored.state).to eq(original.state)
      expect(restored.local_cseq).to eq(original.local_cseq)
      expect(restored.remote_cseq).to eq(original.remote_cseq)
      expect(restored.route_set.map(&:host)).to eq(original.route_set.map(&:host))
      expect(restored.remote_target.host).to eq(original.remote_target.host)
      expect(restored.local_uri.host).to eq(original.local_uri.host)
      expect(restored.remote_uri.host).to eq(original.remote_uri.host)
    end

    it "round-trips with session_expires" do
      raw = "SIP/2.0 200 OK\r\n" \
            "Call-ID: se-trace@uac.test\r\n" \
            "From: <sip:a@uac.test>;tag=from-tag\r\n" \
            "To: <sip:b@example.com>;tag=to-tag\r\n" \
            "CSeq: 1 INVITE\r\n" \
            "Contact: <sip:b@192.168.1.2>\r\n" \
            "Session-Expires: 1800;refresher=uac\r\n" \
            "Via: SIP/2.0/UDP 192.168.1.1;branch=z9hG4bKxx\r\n" \
            "Content-Length: 0\r\n" \
            "\r\n"
      resp = RSIP::Message.parse(raw)
      original = described_class.from_uac(invite_request, resp)
      original.negotiate_session_timer(resp)
      restored = described_class.from_h(original.to_h)
      expect(restored.session_expires).to eq(original.session_expires)
      expect(restored.refresher).to eq(original.refresher)
    end
  end
end
