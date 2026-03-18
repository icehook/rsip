require "spec_helper"

describe RSIP::Resolver::FailoverCache do
  # Helper to build a cache with a controllable clock.
  def cache_at(time, ttl: nil)
    opts = { :clock => -> { time } }
    opts[:ttl] = ttl if ttl
    described_class.new(opts)
  end

  # ---- available? ---------------------------------------------------------- #

  describe "#available?" do
    it "returns true for a server that has never been marked as failed" do
      cache = cache_at(Time.now)
      cache.available?("sip1.example.com:5060").should == true
    end

    it "returns false for a server that was just marked as failed" do
      now = Time.now
      cache = cache_at(now, :ttl => 30)
      cache.mark_failure("sip1.example.com:5060", "timeout")
      cache.available?("sip1.example.com:5060").should == false
    end

    it "returns false when the failure is within the TTL window" do
      base_time = Time.now
      clock_time = base_time
      cache = described_class.new(:ttl => 30, :clock => -> { clock_time })

      cache.mark_failure("sip1.example.com:5060")

      # Advance clock by less than TTL
      clock_time = base_time + 29
      cache.available?("sip1.example.com:5060").should == false
    end

    it "returns true once the TTL has elapsed" do
      base_time = Time.now
      clock_time = base_time
      cache = described_class.new(:ttl => 30, :clock => -> { clock_time })

      cache.mark_failure("sip1.example.com:5060")

      # Advance clock to exactly TTL boundary
      clock_time = base_time + 30
      cache.available?("sip1.example.com:5060").should == true
    end

    it "returns true when the failure has expired beyond the TTL" do
      base_time = Time.now
      clock_time = base_time
      cache = described_class.new(:ttl => 30, :clock => -> { clock_time })

      cache.mark_failure("sip1.example.com:5060")

      clock_time = base_time + 60
      cache.available?("sip1.example.com:5060").should == true
    end

    it "uses the default TTL of 30 seconds when none is provided" do
      base_time = Time.now
      clock_time = base_time
      cache = described_class.new(:clock => -> { clock_time })

      cache.mark_failure("host:5060")

      clock_time = base_time + 29
      cache.available?("host:5060").should == false

      clock_time = base_time + 30
      cache.available?("host:5060").should == true
    end
  end

  # ---- mark_success -------------------------------------------------------- #

  describe "#mark_success" do
    it "removes the server from the failure cache, making it available again" do
      now = Time.now
      cache = cache_at(now, :ttl => 30)

      cache.mark_failure("sip1.example.com:5060", "connection error")
      cache.available?("sip1.example.com:5060").should == false

      cache.mark_success("sip1.example.com:5060")
      cache.available?("sip1.example.com:5060").should == true
    end

    it "is a no-op when the server was never marked as failed" do
      cache = cache_at(Time.now)
      expect { cache.mark_success("sip1.example.com:5060") }.not_to raise_error
      cache.available?("sip1.example.com:5060").should == true
    end
  end

  # ---- mark_failure -------------------------------------------------------- #

  describe "#mark_failure" do
    it "accepts a reason argument" do
      now = Time.now
      cache = cache_at(now)
      expect { cache.mark_failure("host:5060", "5xx response") }.not_to raise_error
      cache.available?("host:5060").should == false
    end

    it "accepts a nil reason" do
      now = Time.now
      cache = cache_at(now)
      expect { cache.mark_failure("host:5060", nil) }.not_to raise_error
      cache.available?("host:5060").should == false
    end

    it "accepts no reason argument" do
      now = Time.now
      cache = cache_at(now)
      expect { cache.mark_failure("host:5060") }.not_to raise_error
      cache.available?("host:5060").should == false
    end

    it "records the most recent failure, overwriting a previous one" do
      base_time = Time.now
      clock_time = base_time
      cache = described_class.new(:ttl => 30, :clock => -> { clock_time })

      # First failure at t=0
      cache.mark_failure("host:5060")

      # Advance past TTL so it would be available
      clock_time = base_time + 35
      cache.available?("host:5060").should == true

      # Mark failed again at t=35
      cache.mark_failure("host:5060")
      cache.available?("host:5060").should == false
    end

    it "tracks multiple servers independently" do
      now = Time.now
      cache = cache_at(now)

      cache.mark_failure("sip1.example.com:5060")
      cache.available?("sip1.example.com:5060").should == false
      cache.available?("sip2.example.com:5060").should == true
    end
  end

  # ---- get_next_server ----------------------------------------------------- #

  describe "#get_next_server" do
    it "returns the first server when all servers are available" do
      cache = cache_at(Time.now)
      servers = [
        ["sip1.example.com", 5060],
        ["sip2.example.com", 5060]
      ]

      cache.get_next_server(servers).should == ["sip1.example.com", 5060]
    end

    it "skips failed servers and returns the next available one" do
      now = Time.now
      cache = cache_at(now, :ttl => 30)
      cache.mark_failure("sip1.example.com:5060")

      servers = [
        ["sip1.example.com", 5060],
        ["sip2.example.com", 5060]
      ]

      cache.get_next_server(servers).should == ["sip2.example.com", 5060]
    end

    it "returns nil when all servers are unavailable" do
      now = Time.now
      cache = cache_at(now, :ttl => 30)
      cache.mark_failure("sip1.example.com:5060")
      cache.mark_failure("sip2.example.com:5060")

      servers = [
        ["sip1.example.com", 5060],
        ["sip2.example.com", 5060]
      ]

      cache.get_next_server(servers).should be_nil
    end

    it "returns nil for an empty server list" do
      cache = cache_at(Time.now)
      cache.get_next_server([]).should be_nil
    end

    it "returns nil for a nil server list" do
      cache = cache_at(Time.now)
      cache.get_next_server(nil).should be_nil
    end

    it "accepts hash-format servers as returned by TransportSelector" do
      now = Time.now
      cache = cache_at(now, :ttl => 30)
      cache.mark_failure("sip1.example.com:5060")

      servers = [
        { :host => "sip1.example.com", :port => 5060 },
        { :host => "sip2.example.com", :port => 5060 }
      ]

      cache.get_next_server(servers).should == { :host => "sip2.example.com", :port => 5060 }
    end

    it "returns the first available server after a failed server is marked successful" do
      now = Time.now
      cache = cache_at(now, :ttl => 30)
      cache.mark_failure("sip1.example.com:5060")

      servers = [
        ["sip1.example.com", 5060],
        ["sip2.example.com", 5060]
      ]

      cache.get_next_server(servers).should == ["sip2.example.com", 5060]

      cache.mark_success("sip1.example.com:5060")
      cache.get_next_server(servers).should == ["sip1.example.com", 5060]
    end

    it "returns the first server once TTL has expired" do
      base_time = Time.now
      clock_time = base_time
      cache = described_class.new(:ttl => 30, :clock => -> { clock_time })
      cache.mark_failure("sip1.example.com:5060")

      servers = [["sip1.example.com", 5060], ["sip2.example.com", 5060]]

      clock_time = base_time + 29
      cache.get_next_server(servers).should == ["sip2.example.com", 5060]

      clock_time = base_time + 30
      cache.get_next_server(servers).should == ["sip1.example.com", 5060]
    end

    it "returns a single available server from a one-element list" do
      cache = cache_at(Time.now)
      servers = [["sip1.example.com", 5060]]
      cache.get_next_server(servers).should == ["sip1.example.com", 5060]
    end
  end

  # ---- DEFAULT_TTL constant ----------------------------------------------- #

  describe "DEFAULT_TTL" do
    it "is 30 seconds per RFC 3263 Section 5" do
      described_class::DEFAULT_TTL.should == 30
    end
  end
end
