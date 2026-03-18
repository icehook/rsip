require "spec_helper"

describe RSIP::Resolver::SRVResolver do
  # Reuse the same FakeBackend pattern established in transport_selector_spec.rb.
  class FakeSRVBackend < RSIP::Message::Resolver::Backend
    def initialize(srv_data = {})
      @srv_data = srv_data
    end

    def lookup_srv(name)
      @srv_data[name] || []
    end
  end

  def resolver_with(srv_data)
    described_class.new(:backend => FakeSRVBackend.new(srv_data))
  end

  # ---- Return format ------------------------------------------------------- #

  describe "#resolve_srv" do
    it "returns an array of [host, port, priority, weight] tuples" do
      resolver = resolver_with(
        "_sip._tcp.example.com" => [
          { :priority => 10, :weight => 20, :port => 5060, :target => "sip1.example.com" }
        ]
      )

      result = resolver.resolve_srv("_sip._tcp", "example.com")

      result.should be_an(Array)
      result.length.should == 1
      result.first.should == ["sip1.example.com", 5060, 10, 20]
    end

    it "returns an empty array when no SRV records are found" do
      resolver = resolver_with({})

      result = resolver.resolve_srv("_sip._tcp", "example.com")

      result.should == []
    end

    it "returns an empty array when service_name is nil" do
      resolver = resolver_with({})

      result = resolver.resolve_srv(nil, "example.com")

      result.should == []
    end

    it "returns an empty array when service_name is blank" do
      resolver = resolver_with({})

      result = resolver.resolve_srv("", "example.com")

      result.should == []
    end

    it "returns an empty array when domain is nil" do
      resolver = resolver_with({})

      result = resolver.resolve_srv("_sip._tcp", nil)

      result.should == []
    end

    it "returns an empty array when domain is blank" do
      resolver = resolver_with({})

      result = resolver.resolve_srv("_sip._tcp", "")

      result.should == []
    end

    it "constructs the SRV name as service_name.domain" do
      queried = nil
      backend = Class.new(RSIP::Message::Resolver::Backend) do
        define_method(:lookup_srv) do |name|
          queried = name
          []
        end
      end.new
      resolver = described_class.new(:backend => backend)

      resolver.resolve_srv("_sip._udp", "carrier.net")

      queried.should == "_sip._udp.carrier.net"
    end
  end

  # ---- Priority ordering (RFC 2782) --------------------------------------- #

  describe "priority ordering" do
    it "returns lower-priority (numerically lower) records first" do
      resolver = resolver_with(
        "_sip._tcp.example.com" => [
          { :priority => 20, :weight => 10, :port => 5060, :target => "secondary.example.com" },
          { :priority => 10, :weight => 10, :port => 5060, :target => "primary.example.com" }
        ]
      )

      result = resolver.resolve_srv("_sip._tcp", "example.com")

      result.first[2].should == 10
      result.last[2].should == 20
      result.first[0].should == "primary.example.com"
      result.last[0].should == "secondary.example.com"
    end

    it "preserves all records across multiple priority levels" do
      resolver = resolver_with(
        "_sip._udp.example.com" => [
          { :priority => 30, :weight => 5, :port => 5060, :target => "c.example.com" },
          { :priority => 10, :weight => 5, :port => 5060, :target => "a.example.com" },
          { :priority => 20, :weight => 5, :port => 5060, :target => "b.example.com" }
        ]
      )

      result = resolver.resolve_srv("_sip._udp", "example.com")

      result.length.should == 3
      result.collect { |r| r[2] }.should == [10, 20, 30]
    end

    it "groups equal-priority records together before higher-priority groups" do
      resolver = resolver_with(
        "_sip._tcp.example.com" => [
          { :priority => 20, :weight => 10, :port => 5060, :target => "b.example.com" },
          { :priority => 10, :weight => 10, :port => 5060, :target => "a1.example.com" },
          { :priority => 10, :weight => 10, :port => 5060, :target => "a2.example.com" }
        ]
      )

      result = resolver.resolve_srv("_sip._tcp", "example.com")

      result.length.should == 3
      # First two records must both be priority 10
      result[0][2].should == 10
      result[1][2].should == 10
      # Last record is priority 20
      result[2][2].should == 20
      result[2][0].should == "b.example.com"
    end
  end

  # ---- Weight ordering (RFC 2782) ----------------------------------------- #

  describe "weight-based ordering" do
    it "returns all records for equal-priority records regardless of weight" do
      resolver = resolver_with(
        "_sip._tcp.example.com" => [
          { :priority => 10, :weight => 100, :port => 5060, :target => "heavy.example.com" },
          { :priority => 10, :weight => 10, :port => 5060, :target => "light.example.com" }
        ]
      )

      result = resolver.resolve_srv("_sip._tcp", "example.com")

      result.length.should == 2
      result.collect { |r| r[2] }.uniq.should == [10]
      result.collect { |r| r[0] }.sort.should == ["heavy.example.com", "light.example.com"]
    end

    it "handles zero-weight records without raising" do
      resolver = resolver_with(
        "_sip._tcp.example.com" => [
          { :priority => 10, :weight => 0, :port => 5060, :target => "zero.example.com" },
          { :priority => 10, :weight => 0, :port => 5060, :target => "zero2.example.com" }
        ]
      )

      result = resolver.resolve_srv("_sip._tcp", "example.com")

      result.length.should == 2
      result.collect { |r| r[0] }.sort.should == ["zero.example.com", "zero2.example.com"]
    end

    it "includes weight in the returned tuples" do
      resolver = resolver_with(
        "_sip._tcp.example.com" => [
          { :priority => 10, :weight => 42, :port => 5060, :target => "sip.example.com" }
        ]
      )

      result = resolver.resolve_srv("_sip._tcp", "example.com")

      result.first[3].should == 42
    end
  end

  # ---- Record filtering --------------------------------------------------- #

  describe "record filtering" do
    it "excludes records with empty target" do
      resolver = resolver_with(
        "_sip._tcp.example.com" => [
          { :priority => 10, :weight => 10, :port => 5060, :target => "" },
          { :priority => 20, :weight => 10, :port => 5060, :target => "valid.example.com" }
        ]
      )

      result = resolver.resolve_srv("_sip._tcp", "example.com")

      result.length.should == 1
      result.first[0].should == "valid.example.com"
    end

    it "excludes records with port 0" do
      resolver = resolver_with(
        "_sip._tcp.example.com" => [
          { :priority => 10, :weight => 10, :port => 0, :target => "noport.example.com" },
          { :priority => 20, :weight => 10, :port => 5060, :target => "valid.example.com" }
        ]
      )

      result = resolver.resolve_srv("_sip._tcp", "example.com")

      result.length.should == 1
      result.first[0].should == "valid.example.com"
    end

    it "returns empty array when all records are invalid" do
      resolver = resolver_with(
        "_sip._tcp.example.com" => [
          { :priority => 10, :weight => 10, :port => 0, :target => "" }
        ]
      )

      result = resolver.resolve_srv("_sip._tcp", "example.com")

      result.should == []
    end
  end

  # ---- Common SIP service names ------------------------------------------- #

  describe "common SIP service name patterns" do
    [
      ["_sip._udp", 5060],
      ["_sip._tcp", 5060],
      ["_sips._tcp", 5061]
    ].each do |service, port|
      it "resolves #{service}.example.com and returns port #{port}" do
        resolver = resolver_with(
          "#{service}.example.com" => [
            { :priority => 10, :weight => 10, :port => port, :target => "sip.example.com" }
          ]
        )

        result = resolver.resolve_srv(service, "example.com")

        result.should_not be_empty
        result.first[1].should == port
      end
    end
  end

  # ---- Multiple records --------------------------------------------------- #

  it "returns a single record correctly" do
    resolver = resolver_with(
      "_sip._tcp.example.com" => [
        { :priority => 10, :weight => 5, :port => 5060, :target => "sip.example.com" }
      ]
    )

    result = resolver.resolve_srv("_sip._tcp", "example.com")

    result.should == [["sip.example.com", 5060, 10, 5]]
  end

  it "returns multiple records with correct tuple format" do
    resolver = resolver_with(
      "_sip._tcp.example.com" => [
        { :priority => 10, :weight => 20, :port => 5060, :target => "sip1.example.com" },
        { :priority => 20, :weight => 10, :port => 5060, :target => "sip2.example.com" }
      ]
    )

    result = resolver.resolve_srv("_sip._tcp", "example.com")

    result.length.should == 2
    # Priority 10 record comes first
    result.first[0].should == "sip1.example.com"
    result.first[2].should == 10
    result.first[3].should == 20
    # Priority 20 record comes second
    result.last[0].should == "sip2.example.com"
    result.last[2].should == 20
    result.last[3].should == 10
  end
end
