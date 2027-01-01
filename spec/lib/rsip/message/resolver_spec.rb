require "spec_helper"

include RSIP::Message

describe RSIP::Message::Resolver do
  class FakeResolverBackend < RSIP::Message::Resolver::Backend
    attr_reader :calls

    def initialize(data = {})
      @data = data.with_indifferent_access
      @calls = []
    end

    def lookup_naptr(domain)
      @calls << [:naptr, domain]
      @data[:naptr] && @data[:naptr][domain] ? @data[:naptr][domain] : []
    end

    def lookup_srv(name)
      @calls << [:srv, name]
      @data[:srv] && @data[:srv][name] ? @data[:srv][name] : []
    end

    def lookup_a(name)
      @calls << [:a, name]
      @data[:a] && @data[:a][name] ? @data[:a][name] : []
    end

    def lookup_aaaa(name)
      @calls << [:aaaa, name]
      @data[:aaaa] && @data[:aaaa][name] ? @data[:aaaa][name] : []
    end
  end

  it "resolves numeric target without DNS lookups" do
    backend = FakeResolverBackend.new
    candidates = RSIP::Message::Resolver.resolve("sip:user@192.0.2.10:5090;transport=tcp", :backend => backend)

    candidates.length.should == 1
    candidates.first[:host].should == "192.0.2.10"
    candidates.first[:port].should == 5090
    candidates.first[:transport].should == "tcp"
    backend.calls.should == []
  end

  it "defaults numeric SIP and SIPS targets to UDP and TLS respectively without DNS" do
    backend = FakeResolverBackend.new

    sip = RSIP::Message::Resolver.resolve("sip:user@192.0.2.10", :backend => backend)
    sips = RSIP::Message::Resolver.resolve("sips:user@192.0.2.10", :backend => backend)

    sip.should == [{ :transport => "udp", :host => "192.0.2.10", :port => 5060, :source => "numeric_target" }]
    sips.should == [{ :transport => "tls", :host => "192.0.2.10", :port => 5061, :source => "numeric_target" }]
    backend.calls.should be_empty
  end

  it "uses UDP for a SIP hostname with an explicit port and bypasses NAPTR and SRV" do
    backend = FakeResolverBackend.new(:a => { "example.com" => ["203.0.113.10"] })

    candidates = RSIP::Message::Resolver.resolve("sip:user@example.com:5070", :backend => backend)

    candidates.should == [{ :transport => "udp", :host => "203.0.113.10", :port => 5070, :source => "explicit_port" }]
    backend.calls.should == [[:a, "example.com"], [:aaaa, "example.com"]]
  end

  it "uses maddr target before host and falls back to host A/AAAA lookups" do
    backend = FakeResolverBackend.new(
      :a => {
        "proxy.example.com" => ["198.51.100.10"]
      },
      :aaaa => {
        "proxy.example.com" => ["2001:db8::10"]
      }
    )

    candidates = RSIP::Message::Resolver.resolve("sip:user@example.com;maddr=proxy.example.com", :backend => backend)

    candidates.length.should == 2
    candidates.collect { |c| c[:host] }.should == ["198.51.100.10", "2001:db8::10"]
    backend.calls.should include([:a, "proxy.example.com"])
  end

  it "respects explicit transport and explicit port with hostname target" do
    backend = FakeResolverBackend.new(
      :a => {
        "example.com" => ["203.0.113.10"]
      }
    )

    candidates = RSIP::Message::Resolver.resolve("sip:user@example.com:5070;transport=tcp", :backend => backend)

    candidates.length.should == 1
    candidates.first[:transport].should == "tcp"
    candidates.first[:port].should == 5070
    candidates.first[:source].should == "explicit_port"
  end

  it "uses TLS and preserves a SIPS hostname's explicit port" do
    backend = FakeResolverBackend.new(:a => { "example.com" => ["203.0.113.10"] })

    candidates = RSIP::Message::Resolver.resolve("sips:user@example.com:5071", :backend => backend)

    candidates.should == [{ :transport => "tls", :host => "203.0.113.10", :port => 5071, :source => "explicit_port" }]
    backend.calls.should == [[:a, "example.com"], [:aaaa, "example.com"]]
  end

  it "forces tls for sips uri regardless of transport param" do
    backend = FakeResolverBackend.new(
      :a => {
        "example.com" => ["203.0.113.50"]
      }
    )

    candidates = RSIP::Message::Resolver.resolve("sips:user@example.com;transport=udp", :backend => backend)

    candidates.should_not be_empty
    candidates.first[:transport].should == "tls"
    candidates.first[:port].should == 5061
  end

  it "uses NAPTR replacement then SRV records when available" do
    backend = FakeResolverBackend.new(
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
          {
            :priority => 10,
            :weight => 5,
            :port => 5060,
            :target => "sip1.example.com"
          }
        ]
      }
    )

    candidates = RSIP::Message::Resolver.resolve("sip:user@example.com", :backend => backend,
                                                  :transport => :tcp)

    candidates.length.should == 1
    candidates.first[:host].should == "sip1.example.com"
    candidates.first[:transport].should == "tcp"
    candidates.first[:source].should == "naptr_srv"
  end

  it "falls back to srv lookup by supported transports when no NAPTR exists" do
    backend = FakeResolverBackend.new(
      :srv => {
        "_sip._udp.example.com" => [
          {
            :priority => 0,
            :weight => 10,
            :port => 5060,
            :target => "udp.example.com"
          }
        ]
      }
    )

    candidates = RSIP::Message::Resolver.resolve("sip:user@example.com", :backend => backend, :supported_transports => [:udp, :tcp])

    candidates.length.should == 1
    candidates.first[:host].should == "udp.example.com"
    candidates.first[:transport].should == "udp"
    candidates.first[:source].should == "srv"
  end

  it "skips unsupported NAPTR services and uses supported ones" do
    backend = FakeResolverBackend.new(
      :naptr => {
        "example.com" => [
          {
            :order => 10,
            :preference => 10,
            :service => "SIP+D2X",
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
          {
            :priority => 0,
            :weight => 5,
            :port => 5060,
            :target => "udp2.example.com"
          }
        ]
      }
    )

    candidates = RSIP::Message::Resolver.resolve("sip:user@example.com", :backend => backend, :supported_transports => [:udp, :tcp])

    candidates.length.should == 1
    candidates.first[:host].should == "udp2.example.com"
    candidates.first[:transport].should == "udp"
  end

  it "uses lowest order and preference NAPTR first" do
    backend = FakeResolverBackend.new(
      :naptr => {
        "example.com" => [
          {
            :order => 100,
            :preference => 50,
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
          {
            :priority => 0,
            :weight => 10,
            :port => 5060,
            :target => "first.example.com"
          }
        ],
        "_sip._tcp.example.com" => [
          {
            :priority => 0,
            :weight => 10,
            :port => 5060,
            :target => "second.example.com"
          }
        ]
      }
    )

    candidates = RSIP::Message::Resolver.resolve("sip:user@example.com", :backend => backend)

    candidates.length.should == 1
    candidates.first[:host].should == "first.example.com"
    backend.calls.should include([:srv, "_sip._udp.example.com"])
  end
end
