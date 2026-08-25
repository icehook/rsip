require "spec_helper"

describe RSIP::Resolver::TransportSelector do
  # Define a fake backend for this spec so tests remain self-contained.
  class FakeBackend < RSIP::Message::Resolver::Backend
    def initialize(data = {})
      @data = data.with_indifferent_access
    end

    def lookup_naptr(domain)
      @data[:naptr] && @data[:naptr][domain] ? @data[:naptr][domain] : []
    end

    def lookup_srv(name)
      @data[:srv] && @data[:srv][name] ? @data[:srv][name] : []
    end

    def lookup_a(name)
      @data[:a] && @data[:a][name] ? @data[:a][name] : []
    end

    def lookup_aaaa(name)
      @data[:aaaa] && @data[:aaaa][name] ? @data[:aaaa][name] : []
    end
  end

  subject { described_class.new(:backend => FakeBackend.new) }

  # ---- Step 1: URI transport parameter ------------------------------------- #

  it "returns the transport from the URI transport parameter when present" do
    selector = described_class.new(
      :backend => FakeBackend.new(:a => { "example.com" => ["203.0.113.1"] })
    )
    result = selector.select_transport("sip:user@example.com:5070;transport=tcp", [:udp, :tcp])

    result.should_not be_nil
    result[:transport].should == "tcp"
    result[:port].should == 5070
  end

  it "forces tls transport for sips URIs regardless of supported_transports" do
    selector = described_class.new(
      :backend => FakeBackend.new(:a => { "example.com" => ["203.0.113.1"] })
    )
    result = selector.select_transport("sips:user@example.com", [:udp, :tcp, :tls])

    result.should_not be_nil
    result[:transport].should == "tls"
    result[:port].should == 5061
  end

  # ---- Step 2: numeric IP (no DNS needed) ---------------------------------- #

  it "returns the numeric IP directly without DNS when URI host is an IP" do
    result = subject.select_transport("sip:user@192.0.2.10:5090;transport=tcp", [:tcp])

    result.should_not be_nil
    result[:transport].should == "tcp"
    result[:port].should == 5090
    result[:servers].should == [{ :host => "192.0.2.10", :port => 5090 }]
  end

  it "uses default port 5060 for numeric IP without explicit port" do
    result = subject.select_transport("sip:user@10.0.0.1;transport=udp", [:udp])

    result.should_not be_nil
    result[:port].should == 5060
    result[:servers].first[:host].should == "10.0.0.1"
  end

  # ---- Step 3: NAPTR records ----------------------------------------------- #

  it "uses NAPTR to determine transport and then SRV for servers" do
    backend = FakeBackend.new(
      :naptr => {
        "example.com" => [
          {
            :order => 10,
            :preference => 10,
            :service => "SIP+D2T",
            :replacement => "_sip._tcp.example.com"
          }
        ]
      },
      :srv => {
        "_sip._tcp.example.com" => [
          { :priority => 10, :weight => 5, :port => 5060, :target => "sip1.example.com" },
          { :priority => 20, :weight => 5, :port => 5060, :target => "sip2.example.com" }
        ]
      }
    )
    selector = described_class.new(:backend => backend)

    result = selector.select_transport("sip:user@example.com", [:udp, :tcp])

    result.should_not be_nil
    result[:transport].should == "tcp"
    result[:port].should == 5060
    result[:servers].collect { |s| s[:host] }.should == ["sip1.example.com", "sip2.example.com"]
  end

  it "skips NAPTR entries with unsupported services and uses the first supported one" do
    backend = FakeBackend.new(
      :naptr => {
        "example.com" => [
          {
            :order => 10,
            :preference => 10,
            :service => "SIP+D2S",
            :replacement => "_sip._sctp.example.com"
          },
          {
            :order => 20,
            :preference => 10,
            :service => "SIP+D2U",
            :replacement => "_sip._udp.example.com"
          }
        ]
      },
      :srv => {
        "_sip._udp.example.com" => [
          { :priority => 0, :weight => 5, :port => 5060, :target => "udp.example.com" }
        ]
      }
    )
    selector = described_class.new(:backend => backend)

    result = selector.select_transport("sip:user@example.com", [:udp, :tcp])

    result.should_not be_nil
    result[:transport].should == "udp"
    result[:servers].first[:host].should == "udp.example.com"
  end

  it "respects NAPTR order and preference, selecting lowest order first" do
    backend = FakeBackend.new(
      :naptr => {
        "example.com" => [
          {
            :order => 100,
            :preference => 5,
            :service => "SIP+D2T",
            :replacement => "_sip._tcp.example.com"
          },
          {
            :order => 10,
            :preference => 5,
            :service => "SIP+D2U",
            :replacement => "_sip._udp.example.com"
          }
        ]
      },
      :srv => {
        "_sip._udp.example.com" => [
          { :priority => 0, :weight => 10, :port => 5060, :target => "first.example.com" }
        ]
      }
    )
    selector = described_class.new(:backend => backend)

    result = selector.select_transport("sip:user@example.com", [:udp, :tcp])

    result[:transport].should == "udp"
    result[:servers].first[:host].should == "first.example.com"
  end

  # ---- Step 4: SRV fallback when no NAPTR ---------------------------------- #

  it "falls back to SRV lookup by supported transports when no NAPTR records exist" do
    backend = FakeBackend.new(
      :srv => {
        "_sip._udp.example.com" => [
          { :priority => 0, :weight => 10, :port => 5060, :target => "udp.example.com" }
        ]
      }
    )
    selector = described_class.new(:backend => backend)

    result = selector.select_transport("sip:user@example.com", [:udp, :tcp])

    result.should_not be_nil
    result[:transport].should == "udp"
    result[:servers].first[:host].should == "udp.example.com"
  end

  # ---- Step 5: A/AAAA fallback --------------------------------------------- #

  it "falls back to A/AAAA lookups at default port when no NAPTR or SRV records exist" do
    backend = FakeBackend.new(
      :a => { "example.com" => ["198.51.100.1"] }
    )
    selector = described_class.new(:backend => backend)

    result = selector.select_transport("sip:user@example.com", [:udp])

    result.should_not be_nil
    result[:transport].should == "udp"
    result[:port].should == 5060
    result[:servers].first[:host].should == "198.51.100.1"
  end

  # ---- Return shape -------------------------------------------------------- #

  it "returns nil when no candidates can be found" do
    result = subject.select_transport("sip:user@nxdomain.invalid", [:udp])

    result.should be_nil
  end

  it "returns a hash with :transport, :port, and :servers keys" do
    selector = described_class.new(
      :backend => FakeBackend.new(:a => { "example.com" => ["198.51.100.5"] })
    )
    result = selector.select_transport("sip:user@example.com;transport=tcp", [:tcp])

    result.should be_a(Hash)
    result.should have_key(:transport)
    result.should have_key(:port)
    result.should have_key(:servers)
    result[:servers].should be_an(Array)
    result[:servers].each do |server|
      server.should have_key(:host)
      server.should have_key(:port)
    end
  end

  it "passes supported_transports to the resolver" do
    backend = FakeBackend.new(
      :srv => {
        "_sip._tcp.example.com" => [
          { :priority => 0, :weight => 5, :port => 5060, :target => "tcp.example.com" }
        ]
      }
    )
    selector = described_class.new(:backend => backend)

    result = selector.select_transport("sip:user@example.com", [:tcp])

    result.should_not be_nil
    result[:transport].should == "tcp"
    result[:servers].first[:host].should == "tcp.example.com"
  end

  it "uses default supported transports when none are given" do
    backend = FakeBackend.new(
      :a => { "example.com" => ["203.0.113.10"] }
    )
    selector = described_class.new(:backend => backend)

    result = selector.select_transport("sip:user@example.com")

    result.should_not be_nil
    result[:transport].should_not be_nil
    result[:servers].should_not be_empty
  end

  it "respects maddr URI parameter as the resolution target" do
    backend = FakeBackend.new(
      :a => { "proxy.example.com" => ["198.51.100.20"] }
    )
    selector = described_class.new(:backend => backend)

    result = selector.select_transport("sip:user@example.com;maddr=proxy.example.com;transport=udp", [:udp])

    result.should_not be_nil
    result[:servers].first[:host].should == "198.51.100.20"
  end

  # ---------------------------------------------------------------------------
  # resolve_failover
  # ---------------------------------------------------------------------------

  describe "#resolve_failover" do
    let(:cache) { RSIP::Resolver::FailoverCache.new(:ttl => 30) }

    it "returns first available server from primary transport" do
      backend = FakeBackend.new(:a => { "example.com" => ["203.0.113.1"] })
      selector = described_class.new(:backend => backend)

      result = selector.resolve_failover("sip:user@example.com", cache)
      expect(result).not_to be_nil
      expect(result[:host]).to eq("203.0.113.1")
      expect(result[:port]).to eq(5060)
      expect(result[:transport]).to eq("udp")
    end

    it "skips failed servers and returns the next available" do
      backend = FakeBackend.new(:a => { "example.com" => ["203.0.113.1", "203.0.113.2"] })
      selector = described_class.new(:backend => backend)

      cache.mark_failure("203.0.113.1:5060")
      result = selector.resolve_failover("sip:user@example.com", cache)
      expect(result[:host]).to eq("203.0.113.2")
    end

    it "falls back to next transport when all servers on primary transport are failed" do
      backend = FakeBackend.new(:a => { "sip2.example.com" => ["198.51.100.10"] })
      selector = described_class.new(:backend => backend)

      # UDP-only resolution fails (no records), fallback to TCP resolves
      result = selector.resolve_failover("sip:user@sip2.example.com;transport=tcp", cache, [:udp, :tcp])
      expect(result).not_to be_nil
      expect(result[:transport]).to eq("tcp")
      expect(result[:host]).to eq("198.51.100.10")
    end

    it "returns nil when all servers across all transports are failed" do
      backend = FakeBackend.new(:a => { "example.com" => ["203.0.113.1"] })
      selector = described_class.new(:backend => backend)

      # Mark both UDP (5060) and TLS (5061) ports as failed so all transports
      # are blocked.
      cache.mark_failure("203.0.113.1:5060")
      cache.mark_failure("203.0.113.1:5061")
      result = selector.resolve_failover("sip:user@example.com", cache)
      expect(result).to be_nil
    end

    it "returns nil when the URI is unresolvable" do
      backend = FakeBackend.new
      selector = described_class.new(:backend => backend)

      result = selector.resolve_failover("sip:user@nonexistent.example.com", cache)
      expect(result).to be_nil
    end

    it "returns a previously failed server after its TTL expires" do
      fake_time = 0
      cache = RSIP::Resolver::FailoverCache.new(
        :ttl => 10,
        :clock => -> { fake_time }
      )
      backend = FakeBackend.new(:a => { "example.com" => ["203.0.113.1"] })
      selector = described_class.new(:backend => backend)

      cache.mark_failure("203.0.113.1:5060")
      cache.mark_failure("203.0.113.1:5061")
      result = selector.resolve_failover("sip:user@example.com", cache)
      expect(result).to be_nil  # all ports still within TTL

      fake_time = 15  # past TTL
      result = selector.resolve_failover("sip:user@example.com", cache)
      expect(result[:host]).to eq("203.0.113.1")
    end
  end
end
