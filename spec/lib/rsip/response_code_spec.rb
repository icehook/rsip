require "spec_helper"

describe RSIP::ResponseCode do
  # ------------------------------------------------------------------
  # Construction and value helpers
  # ------------------------------------------------------------------
  describe "construction" do
    it "accepts an integer code" do
      rc = RSIP::ResponseCode.new(200)
      rc.code.should == 200
    end

    it "accepts a string code and converts to integer" do
      rc = RSIP::ResponseCode.new("404")
      rc.code.should == 404
    end

    it "#to_i returns the integer code" do
      RSIP::ResponseCode.new(180).to_i.should == 180
    end

    it "#to_s returns the code as a string" do
      RSIP::ResponseCode.new(200).to_s.should == "200"
    end
  end

  # ------------------------------------------------------------------
  # Equality
  # ------------------------------------------------------------------
  describe "#==" do
    it "equals another ResponseCode with the same code" do
      RSIP::ResponseCode.new(200).should == RSIP::ResponseCode.new(200)
    end

    it "equals an integer with the same value" do
      RSIP::ResponseCode.new(200).should == 200
    end

    it "does not equal a different code" do
      RSIP::ResponseCode.new(200).should_not == RSIP::ResponseCode.new(404)
    end

    it "does not equal a non-numeric object" do
      (RSIP::ResponseCode.new(200) == "200").should be false
    end
  end

  # ------------------------------------------------------------------
  # #reason_phrase
  # ------------------------------------------------------------------
  describe "#reason_phrase" do
    {
      100 => "Trying",
      180 => "Ringing",
      181 => "Call Being Forwarded",
      182 => "Call Queued",
      183 => "Session Progress",
      200 => "OK",
      202 => "Accepted",
      300 => "Multiple Choices",
      301 => "Moved Permanently",
      302 => "Moved Temporarily",
      305 => "Use Proxy",
      380 => "Alternative Service",
      400 => "Bad Request",
      401 => "Unauthorized",
      403 => "Forbidden",
      404 => "Not Found",
      480 => "Temporarily Unavailable",
      486 => "Busy Here",
      487 => "Request Terminated",
      500 => "Server Internal Error",
      503 => "Service Unavailable",
      513 => "Message Too Large",
      600 => "Busy Everywhere",
      603 => "Declined",
      604 => "Does Not Exist Anywhere",
      605 => "Not Acceptable"
    }.each do |code, phrase|
      it "returns '#{phrase}' for #{code}" do
        RSIP::ResponseCode.new(code).reason_phrase.should == phrase
      end
    end

    it "returns nil for an unrecognized code" do
      RSIP::ResponseCode.new(999).reason_phrase.should be_nil
    end
  end

  # ------------------------------------------------------------------
  # #category
  # ------------------------------------------------------------------
  describe "#category" do
    it "returns :provisional for 1xx" do
      RSIP::ResponseCode.new(100).category.should == :provisional
      RSIP::ResponseCode.new(180).category.should == :provisional
      RSIP::ResponseCode.new(183).category.should == :provisional
    end

    it "returns :success for 2xx" do
      RSIP::ResponseCode.new(200).category.should == :success
      RSIP::ResponseCode.new(202).category.should == :success
    end

    it "returns :redirect for 3xx" do
      RSIP::ResponseCode.new(300).category.should == :redirect
      RSIP::ResponseCode.new(302).category.should == :redirect
      RSIP::ResponseCode.new(380).category.should == :redirect
    end

    it "returns :client_error for 4xx" do
      RSIP::ResponseCode.new(400).category.should == :client_error
      RSIP::ResponseCode.new(404).category.should == :client_error
      RSIP::ResponseCode.new(486).category.should == :client_error
    end

    it "returns :server_error for 5xx" do
      RSIP::ResponseCode.new(500).category.should == :server_error
      RSIP::ResponseCode.new(503).category.should == :server_error
      RSIP::ResponseCode.new(513).category.should == :server_error
    end

    it "returns :global_failure for 6xx" do
      RSIP::ResponseCode.new(600).category.should == :global_failure
      RSIP::ResponseCode.new(603).category.should == :global_failure
      RSIP::ResponseCode.new(606).category.should == :global_failure
    end

    it "returns nil for code outside 100-699" do
      RSIP::ResponseCode.new(99).category.should be_nil
      RSIP::ResponseCode.new(700).category.should be_nil
    end
  end

  # ------------------------------------------------------------------
  # Category predicate methods
  # ------------------------------------------------------------------
  describe "category predicates" do
    describe "#provisional?" do
      it "is true for 1xx codes" do
        RSIP::ResponseCode.new(100).provisional?.should be true
        RSIP::ResponseCode.new(199).provisional?.should be true
      end

      it "is false outside 1xx" do
        RSIP::ResponseCode.new(200).provisional?.should be false
        RSIP::ResponseCode.new(99).provisional?.should be false
      end
    end

    describe "#success?" do
      it "is true for 2xx codes" do
        RSIP::ResponseCode.new(200).success?.should be true
        RSIP::ResponseCode.new(202).success?.should be true
      end

      it "is false outside 2xx" do
        RSIP::ResponseCode.new(180).success?.should be false
        RSIP::ResponseCode.new(300).success?.should be false
      end
    end

    describe "#redirect?" do
      it "is true for 3xx codes" do
        RSIP::ResponseCode.new(300).redirect?.should be true
        RSIP::ResponseCode.new(302).redirect?.should be true
      end

      it "is false outside 3xx" do
        RSIP::ResponseCode.new(200).redirect?.should be false
        RSIP::ResponseCode.new(400).redirect?.should be false
      end
    end

    describe "#client_error?" do
      it "is true for 4xx codes" do
        RSIP::ResponseCode.new(400).client_error?.should be true
        RSIP::ResponseCode.new(404).client_error?.should be true
        RSIP::ResponseCode.new(499).client_error?.should be true
      end

      it "is false outside 4xx" do
        RSIP::ResponseCode.new(300).client_error?.should be false
        RSIP::ResponseCode.new(500).client_error?.should be false
      end
    end

    describe "#server_error?" do
      it "is true for 5xx codes" do
        RSIP::ResponseCode.new(500).server_error?.should be true
        RSIP::ResponseCode.new(503).server_error?.should be true
        RSIP::ResponseCode.new(513).server_error?.should be true
      end

      it "is false outside 5xx" do
        RSIP::ResponseCode.new(404).server_error?.should be false
        RSIP::ResponseCode.new(600).server_error?.should be false
      end
    end

    describe "#global_failure?" do
      it "is true for 6xx codes" do
        RSIP::ResponseCode.new(600).global_failure?.should be true
        RSIP::ResponseCode.new(603).global_failure?.should be true
        RSIP::ResponseCode.new(606).global_failure?.should be true
      end

      it "is false outside 6xx" do
        RSIP::ResponseCode.new(500).global_failure?.should be false
        RSIP::ResponseCode.new(700).global_failure?.should be false
      end
    end
  end

  # ------------------------------------------------------------------
  # #can_fork?
  # ------------------------------------------------------------------
  describe "#can_fork?" do
    it "is true for provisional (1xx) responses" do
      RSIP::ResponseCode.new(100).can_fork?.should be true
      RSIP::ResponseCode.new(183).can_fork?.should be true
    end

    it "is false for success (2xx) responses" do
      RSIP::ResponseCode.new(200).can_fork?.should be false
      RSIP::ResponseCode.new(202).can_fork?.should be false
    end

    it "is true for redirect (3xx) responses" do
      RSIP::ResponseCode.new(300).can_fork?.should be true
      RSIP::ResponseCode.new(302).can_fork?.should be true
    end

    it "is false for client error (4xx) responses" do
      RSIP::ResponseCode.new(400).can_fork?.should be false
      RSIP::ResponseCode.new(404).can_fork?.should be false
    end

    it "is true for server error (5xx) responses" do
      RSIP::ResponseCode.new(500).can_fork?.should be true
      RSIP::ResponseCode.new(503).can_fork?.should be true
    end

    it "is false for global failure (6xx) responses" do
      RSIP::ResponseCode.new(600).can_fork?.should be false
      RSIP::ResponseCode.new(603).can_fork?.should be false
    end
  end

  # ------------------------------------------------------------------
  # #affects_dialog?
  # ------------------------------------------------------------------
  describe "#affects_dialog?" do
    it "is true for provisional (1xx) responses - creates early dialog" do
      RSIP::ResponseCode.new(180).affects_dialog?.should be true
      RSIP::ResponseCode.new(183).affects_dialog?.should be true
    end

    it "is true for success (2xx) responses - creates confirmed dialog" do
      RSIP::ResponseCode.new(200).affects_dialog?.should be true
      RSIP::ResponseCode.new(202).affects_dialog?.should be true
    end

    it "is false for redirect (3xx) responses" do
      RSIP::ResponseCode.new(300).affects_dialog?.should be false
      RSIP::ResponseCode.new(302).affects_dialog?.should be false
    end

    it "is false for client error (4xx) responses" do
      RSIP::ResponseCode.new(400).affects_dialog?.should be false
      RSIP::ResponseCode.new(404).affects_dialog?.should be false
    end

    it "is false for server error (5xx) responses" do
      RSIP::ResponseCode.new(500).affects_dialog?.should be false
      RSIP::ResponseCode.new(503).affects_dialog?.should be false
    end

    it "is false for global failure (6xx) responses" do
      RSIP::ResponseCode.new(600).affects_dialog?.should be false
      RSIP::ResponseCode.new(603).affects_dialog?.should be false
    end
  end
end
