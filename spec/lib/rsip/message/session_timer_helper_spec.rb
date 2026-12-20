require "spec_helper"

include RSIP::Message

describe RSIP::Message::SessionTimerHelper do
  describe ".session_timer_headers" do
    it "returns an array of header objects" do
      headers = SessionTimerHelper.session_timer_headers
      headers.should be_an(Array)
      headers.should_not be_empty
    end

    it "includes a Session-Expires header with default interval" do
      headers = SessionTimerHelper.session_timer_headers
      se = headers.find { |h| h.default_name == "Session-Expires" }
      se.should_not be_nil
      se.parsed_value.object["expires"].should == 1800
    end

    it "includes a Min-SE header with default minimum" do
      headers = SessionTimerHelper.session_timer_headers
      min_se = headers.find { |h| h.default_name == "Min-SE" }
      min_se.should_not be_nil
      min_se.parsed_value.object["expires"].should == 90
    end

    it "allows custom session_expires value" do
      headers = SessionTimerHelper.session_timer_headers(session_expires: 3600)
      se = headers.find { |h| h.default_name == "Session-Expires" }
      se.parsed_value.object["expires"].should == 3600
    end

    it "allows custom min_se value" do
      headers = SessionTimerHelper.session_timer_headers(min_se: 120)
      min_se = headers.find { |h| h.default_name == "Min-SE" }
      min_se.parsed_value.object["expires"].should == 120
    end

    it "appends refresher parameter when specified" do
      headers = SessionTimerHelper.session_timer_headers(refresher: "uac")
      se = headers.find { |h| h.default_name == "Session-Expires" }
      se.value.should include("refresher=uac")
    end

    it "omits refresher parameter when not specified" do
      headers = SessionTimerHelper.session_timer_headers
      se = headers.find { |h| h.default_name == "Session-Expires" }
      se.value.should_not include("refresher")
    end
  end

  describe ".session_timer_params" do
    def message_with_headers(se:, min_se: nil, refresher: nil)
      se_val = se.to_s
      se_val += ";refresher=#{refresher}" if refresher

      raw = "INVITE sip:bob@example.com SIP/2.0\r\n" \
            "From: <sip:alice@example.com>;tag=a1\r\n" \
            "To: <sip:bob@example.com>\r\n" \
            "Call-ID: st-test@example.com\r\n" \
            "CSeq: 1 INVITE\r\n" \
            "Max-Forwards: 70\r\n" \
            "Session-Expires: #{se_val}\r\n"
      raw += "Min-SE: #{min_se}\r\n" if min_se
      raw += "Content-Length: 0\r\n\r\n"
      RSIP::Message.parse(raw)
    end

    it "extracts session_expires from Session-Expires header" do
      msg = message_with_headers(se: 1800)
      params = SessionTimerHelper.session_timer_params(msg)
      params["session_expires"].should == 1800
    end

    it "extracts min_se from Min-SE header" do
      msg = message_with_headers(se: 1800, min_se: 90)
      params = SessionTimerHelper.session_timer_params(msg)
      params["min_se"].should == 90
    end

    it "extracts refresher param when present" do
      msg = message_with_headers(se: 1800, refresher: "uac")
      params = SessionTimerHelper.session_timer_params(msg)
      params["refresher"].should == "uac"
    end

    it "returns nil refresher when parameter absent" do
      msg = message_with_headers(se: 1800)
      params = SessionTimerHelper.session_timer_params(msg)
      params["refresher"].should be_nil
    end

    it "returns empty hash when no Session-Expires header present" do
      raw = "INVITE sip:bob@example.com SIP/2.0\r\n" \
            "From: <sip:alice@example.com>;tag=a1\r\n" \
            "To: <sip:bob@example.com>\r\n" \
            "Call-ID: x@example.com\r\n" \
            "CSeq: 1 INVITE\r\n" \
            "Content-Length: 0\r\n\r\n"
      msg = RSIP::Message.parse(raw)
      SessionTimerHelper.session_timer_params(msg).should == {}
    end
  end

  describe ".refresh_required?" do
    it "returns true when elapsed time exceeds half the session interval" do
      last = Time.now - 1000
      SessionTimerHelper.refresh_required?(last, 1800).should == true
    end

    it "returns false when elapsed time is less than half the session interval" do
      last = Time.now - 10
      SessionTimerHelper.refresh_required?(last, 1800).should == false
    end

    it "returns false when session_expires is nil" do
      SessionTimerHelper.refresh_required?(Time.now - 999, nil).should == false
    end

    it "returns false when session_expires is zero" do
      SessionTimerHelper.refresh_required?(Time.now - 999, 0).should == false
    end

    it "uses custom refresh_fraction" do
      # With fraction 0.9 and interval 100, refresh after 90s
      last = Time.now - 91
      SessionTimerHelper.refresh_required?(last, 100, refresh_fraction: 0.9).should == true

      last2 = Time.now - 89
      SessionTimerHelper.refresh_required?(last2, 100, refresh_fraction: 0.9).should == false
    end
  end

  describe ".refresher?" do
    it 'returns true when role is :uac and refresher is "uac"' do
      SessionTimerHelper.refresher?(:uac, "uac").should == true
    end

    it 'returns true when role is :uas and refresher is "uas"' do
      SessionTimerHelper.refresher?(:uas, "uas").should == true
    end

    it 'returns false when role is :uac and refresher is "uas"' do
      SessionTimerHelper.refresher?(:uac, "uas").should == false
    end

    # RFC 4028 Section 7.2: a UAC that asked for the timer treats a 2xx without a
    # Session-Expires header as refresher=uac, so it refreshes. RFC 4028 Section
    # 7.3 Table 2: the UAS sets the parameter in its own 2xx, so a nil parameter
    # at a UAS leaves the choice open rather than making the UAS the refresher.
    it "returns true for the UAC and nil for the UAS when refresher is nil" do
      SessionTimerHelper.refresher?(:uac, nil).should == true
      SessionTimerHelper.refresher?(:uas, nil).should be_nil
    end

    it "returns false for unrecognized role" do
      SessionTimerHelper.refresher?(:unknown, nil).should == false
    end
  end
end
