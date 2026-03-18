require "spec_helper"

include RSIP::Message

describe RSIP::Dialog do
  let(:call_id) { "8052373-3546475198-453386@ny75_msc1.example.net" }
  let(:local_tag) { "3546475198-453428" }
  let(:remote_tag) { "610368589" }

  let(:dialog) do
    RSIP::Dialog.new(
      :call_id => call_id,
      :local_tag => local_tag,
      :remote_tag => remote_tag,
      :state => :confirmed,
      :last_cseq => 0
    )
  end

  # A helper that constructs a raw SIP BYE string matching the dialog
  def build_bye(overrides = {})
    cseq = overrides.fetch(:cseq, 2)
    to_tag = overrides.fetch(:to_tag, remote_tag)
    from_tag = overrides.fetch(:from_tag, local_tag)
    bid = overrides.fetch(:call_id, call_id)
    max_fwd = overrides.fetch(:max_forwards, 70)
    branch = overrides.fetch(:branch, "z9hG4bK-unique-branch")

    raw = <<~SIP
      BYE sip:99950246380762@cp108.routengn.net SIP/2.0
      Max-Forwards: #{max_fwd}
      To: <sip:99950246380762@cp108.routengn.net>;tag=#{to_tag}
      From: "4783979336" <sip:4783979336@65.200.189.117>;tag=#{from_tag}
      Call-ID: #{bid}
      CSeq: #{cseq} BYE
      Via: SIP/2.0/UDP 65.200.189.117:5060;branch=#{branch}
    SIP
    raw.gsub("\n", "\r\n")
  end

  # -------------------------------------------------------------------------
  describe "#initialize" do
    it "stores call_id, local_tag, remote_tag, state, route_set and last_cseq" do
      d = RSIP::Dialog.new(:call_id => "abc", :local_tag => "ltag", :remote_tag => "rtag",
                           :state => :early, :route_set => ["sip:proxy.example.com;lr"], :last_cseq => 5)
      d.call_id.should == "abc"
      d.local_tag.should == "ltag"
      d.remote_tag.should == "rtag"
      d.state.should == :early
      d.route_set.should == ["sip:proxy.example.com;lr"]
      d.last_cseq.should == 5
    end

    it "defaults state to :early and last_cseq to 0" do
      d = RSIP::Dialog.new(:call_id => "x", :local_tag => "l", :remote_tag => "r")
      d.state.should == :early
      d.last_cseq.should == 0
    end

    it "allows nil remote_tag (early dialog before provisional response)" do
      d = RSIP::Dialog.new(:call_id => "x", :local_tag => "l")
      d.remote_tag.should be_nil
    end

    it "defaults route_set to an empty array" do
      d = RSIP::Dialog.new(:call_id => "x", :local_tag => "l", :remote_tag => "r")
      d.route_set.should == []
    end
  end

  # -------------------------------------------------------------------------
  describe "#validate_in_dialog_request" do
    it "returns true for a fully valid request" do
      request = Message.parse(build_bye)
      dialog.validate_in_dialog_request(request).should == true
    end

    it "returns an error when To tag does not match remote tag" do
      request = Message.parse(build_bye(:to_tag => "wrong-tag"))
      result = dialog.validate_in_dialog_request(request)
      result.should be_an(Array)
      result.any? { |e| e.include?("To tag") }.should be true
    end

    it "returns an error when From tag does not match local tag" do
      request = Message.parse(build_bye(:from_tag => "wrong-local-tag"))
      result = dialog.validate_in_dialog_request(request)
      result.should be_an(Array)
      result.any? { |e| e.include?("From tag") }.should be true
    end

    it "returns an error when Call-ID does not match" do
      request = Message.parse(build_bye(:call_id => "different-call-id@example.net"))
      result = dialog.validate_in_dialog_request(request)
      result.should be_an(Array)
      result.any? { |e| e.include?("Call-ID") }.should be true
    end

    it "returns an error when CSeq is not greater than last_cseq" do
      d = RSIP::Dialog.new(:call_id => call_id, :local_tag => local_tag,
                           :remote_tag => remote_tag, :state => :confirmed, :last_cseq => 5)
      request = Message.parse(build_bye(:cseq => 3))
      result = d.validate_in_dialog_request(request)
      result.should be_an(Array)
      result.any? { |e| e.include?("CSeq") }.should be true
    end

    it "returns an error when Max-Forwards is 0" do
      request = Message.parse(build_bye(:max_forwards => 0))
      result = dialog.validate_in_dialog_request(request)
      result.should be_an(Array)
      result.any? { |e| e.include?("Max-Forwards") }.should be true
    end

    it "does not error on malformed (non-numeric) Max-Forwards header" do
      raw = build_bye(:max_forwards => -1)
      request = Message.parse(raw)
      # _extract_max_forwards uses /\A\d+\z/ which rejects negative values like -1,
      # so a negative header value is treated as absent and does not trigger an error.
      result = dialog.validate_in_dialog_request(request)
      if result.is_a?(Array)
        result.any? { |e| e.include?("Max-Forwards") }.should be false
      else
        result.should == true
      end
    end

    it "Max-Forwards parsing rejects negative values" do
      raw = build_bye(:max_forwards => -5)
      request = Message.parse(raw)
      # A negative value (-5) cannot match /\A\d+\z/, so it is ignored rather
      # than triggering a max-forwards error - consistent with lenient RSIP behavior.
      result = dialog.validate_in_dialog_request(request)
      result_errors = result.is_a?(Array) ? result : []
      result_errors.any? { |e| e.include?("Max-Forwards") }.should be false
    end

    it "does not return a Max-Forwards error when Max-Forwards header is absent" do
      raw = build_bye.gsub(/Max-Forwards:.*\r\n/, "")
      request = Message.parse(raw)
      result = dialog.validate_in_dialog_request(request)
      # Max-Forwards absent: no Max-Forwards error should be present
      if result.is_a?(Array)
        result.any? { |e| e.include?("Max-Forwards") }.should be false
      else
        result.should == true
      end
    end

    it "returns multiple errors when multiple fields are wrong" do
      request = Message.parse(build_bye(:to_tag => "x", :from_tag => "y", :call_id => "z@host"))
      result = dialog.validate_in_dialog_request(request)
      result.should be_an(Array)
      result.length.should >= 3
    end
  end

  # -------------------------------------------------------------------------
  describe "#apply_route_set" do
    let(:proxy_a) { "sip:proxy-a.example.com;lr" }
    let(:proxy_b) { "sip:proxy-b.example.com;lr" }

    it "returns the request unchanged when route_set is empty" do
      d = RSIP::Dialog.new(:call_id => call_id, :local_tag => local_tag,
                           :remote_tag => remote_tag)
      request = Message.parse(build_bye)
      original_headers = request.headers.dup
      result = d.apply_route_set(request)
      result.should equal(request)
      result.headers.length.should == original_headers.length
    end

    it "prepends loose-route Route headers when route_set is non-empty" do
      d = RSIP::Dialog.new(:call_id => call_id, :local_tag => local_tag,
                           :remote_tag => remote_tag, :state => :confirmed,
                           :route_set => [proxy_a, proxy_b])
      request = Message.parse(build_bye)
      result = d.apply_route_set(request)

      route_headers = result.headers.select { |h| h.is_a?(RSIP::Message::Header::RouteHeader) }
      route_headers.length.should == 2
      route_headers[0].value.should include("proxy-a.example.com")
      route_headers[1].value.should include("proxy-b.example.com")
    end

    it "wraps bare URIs in angle brackets" do
      d = RSIP::Dialog.new(:call_id => call_id, :local_tag => local_tag,
                           :remote_tag => remote_tag, :state => :confirmed,
                           :route_set => ["sip:proxy.example.com;lr"])
      request = Message.parse(build_bye)
      result = d.apply_route_set(request)

      route_headers = result.headers.select { |h| h.is_a?(RSIP::Message::Header::RouteHeader) }
      route_headers.first.value.should start_with("<")
      route_headers.first.value.should end_with(">")
    end

    it "leaves already-bracketed URIs unchanged" do
      d = RSIP::Dialog.new(:call_id => call_id, :local_tag => local_tag,
                           :remote_tag => remote_tag, :state => :confirmed,
                           :route_set => ["<sip:proxy.example.com;lr>"])
      request = Message.parse(build_bye)
      result = d.apply_route_set(request)

      route_headers = result.headers.select { |h| h.is_a?(RSIP::Message::Header::RouteHeader) }
      route_headers.first.value.should == "<sip:proxy.example.com;lr>"
    end

    it "removes existing Route headers before applying the route set" do
      d = RSIP::Dialog.new(:call_id => call_id, :local_tag => local_tag,
                           :remote_tag => remote_tag, :state => :confirmed,
                           :route_set => [proxy_a])
      request = Message.parse(build_bye)
      old_route = RSIP::Message::Header::RouteHeader.new("Route", "<sip:old-route.example.com;lr>")
      request.headers = [old_route] + request.headers

      result = d.apply_route_set(request)
      route_headers = result.headers.select { |h| h.is_a?(RSIP::Message::Header::RouteHeader) }
      route_headers.length.should == 1
      route_headers.first.value.should include("proxy-a.example.com")
    end

    it "handles strict routing (no lr parameter) by inserting remaining routes" do
      strict_proxy = "sip:strict-proxy.example.com"
      next_hop = "sip:next-hop.example.com"
      d = RSIP::Dialog.new(:call_id => call_id, :local_tag => local_tag,
                           :remote_tag => remote_tag, :state => :confirmed,
                           :route_set => [strict_proxy, next_hop])
      request = Message.parse(build_bye)
      result = d.apply_route_set(request)

      route_headers = result.headers.select { |h| h.is_a?(RSIP::Message::Header::RouteHeader) }
      # Only the remaining routes (after first) are added in strict routing mode
      route_headers.length.should == 1
      route_headers.first.value.should include("next-hop.example.com")
    end
  end

  # -------------------------------------------------------------------------
  describe "#detect_and_prevent_loops" do
    it "returns nil for a normal request" do
      request = Message.parse(build_bye)
      dialog.detect_and_prevent_loops(request).should be_nil
    end

    it "returns :max_forwards_exceeded when Max-Forwards is 0" do
      request = Message.parse(build_bye(:max_forwards => 0))
      dialog.detect_and_prevent_loops(request).should == :max_forwards_exceeded
    end

    it "returns nil when Max-Forwards is 1 (not yet zero)" do
      request = Message.parse(build_bye(:max_forwards => 1))
      dialog.detect_and_prevent_loops(request).should be_nil
    end

    it "returns :loop_detected when the same Via branch appears twice" do
      shared_branch = "z9hG4bK-duplicate"
      raw = <<~SIP
        BYE sip:99950246380762@cp108.routengn.net SIP/2.0
        Max-Forwards: 70
        To: <sip:99950246380762@cp108.routengn.net>;tag=#{remote_tag}
        From: "4783979336" <sip:4783979336@65.200.189.117>;tag=#{local_tag}
        Call-ID: #{call_id}
        CSeq: 2 BYE
        Via: SIP/2.0/UDP 1.2.3.4:5060;branch=#{shared_branch}
        Via: SIP/2.0/UDP 5.6.7.8:5060;branch=#{shared_branch}
      SIP
      request = Message.parse(raw.gsub("\n", "\r\n"))
      dialog.detect_and_prevent_loops(request).should == :loop_detected
    end

    it "returns nil when Via branches are all unique" do
      raw = <<~SIP
        BYE sip:99950246380762@cp108.routengn.net SIP/2.0
        Max-Forwards: 70
        To: <sip:99950246380762@cp108.routengn.net>;tag=#{remote_tag}
        From: "4783979336" <sip:4783979336@65.200.189.117>;tag=#{local_tag}
        Call-ID: #{call_id}
        CSeq: 2 BYE
        Via: SIP/2.0/UDP 1.2.3.4:5060;branch=z9hG4bKaaa
        Via: SIP/2.0/UDP 5.6.7.8:5060;branch=z9hG4bKbbb
      SIP
      request = Message.parse(raw.gsub("\n", "\r\n"))
      dialog.detect_and_prevent_loops(request).should be_nil
    end
  end

  # -------------------------------------------------------------------------
  describe "#can_handle_method?" do
    context "when dialog is confirmed" do
      let(:confirmed_dialog) do
        RSIP::Dialog.new(:call_id => call_id, :local_tag => local_tag,
                         :remote_tag => remote_tag, :state => :confirmed)
      end

      it "allows BYE" do
        confirmed_dialog.can_handle_method?("BYE").should be true
      end

      it "allows INVITE" do
        confirmed_dialog.can_handle_method?("INVITE").should be true
      end

      it "allows ACK" do
        confirmed_dialog.can_handle_method?("ACK").should be true
      end

      it "allows INFO" do
        confirmed_dialog.can_handle_method?("INFO").should be true
      end
    end

    context "when dialog is early" do
      let(:early_dialog) do
        RSIP::Dialog.new(:call_id => call_id, :local_tag => local_tag,
                         :remote_tag => remote_tag, :state => :early)
      end

      it "does not allow BYE" do
        early_dialog.can_handle_method?("BYE").should be false
      end

      it "allows CANCEL" do
        early_dialog.can_handle_method?("CANCEL").should be true
      end

      it "allows PRACK" do
        early_dialog.can_handle_method?("PRACK").should be true
      end
    end

    context "when dialog is terminated" do
      let(:terminated_dialog) do
        RSIP::Dialog.new(:call_id => call_id, :local_tag => local_tag,
                         :remote_tag => remote_tag, :state => :terminated)
      end

      it "does not allow BYE" do
        terminated_dialog.can_handle_method?("BYE").should be false
      end

      it "does not allow INVITE" do
        terminated_dialog.can_handle_method?("INVITE").should be false
      end

      it "does not allow any method" do
        %w[INVITE ACK BYE CANCEL OPTIONS REGISTER].each do |m|
          terminated_dialog.can_handle_method?(m).should be false
        end
      end
    end

    it "is case insensitive for method name" do
      dialog.can_handle_method?("bye").should be true
      dialog.can_handle_method?("BYE").should be true
      dialog.can_handle_method?("Bye").should be true
    end
  end

  # -------------------------------------------------------------------------
  describe "state and last_cseq writers" do
    it "allows updating state" do
      d = RSIP::Dialog.new(:call_id => "x", :local_tag => "l", :remote_tag => "r", :state => :early)
      d.state = :confirmed
      d.state.should == :confirmed
    end

    it "allows updating last_cseq" do
      d = RSIP::Dialog.new(:call_id => "x", :local_tag => "l", :remote_tag => "r", :last_cseq => 0)
      d.last_cseq = 3
      d.last_cseq.should == 3
    end
  end
end
