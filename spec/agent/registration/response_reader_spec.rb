# The agent tier itself raises LoadError below Ruby 3.3 (see lib/rsip/agent.rb),
# so these specs only run where the tier is available.
if RUBY_VERSION < "3.3"
  RSpec.describe "RSIP agent tier" do
    it "requires Ruby >= 3.3" do
      skip "RSIP agent tier requires Ruby >= 3.3"
    end
  end
  return
end

require "spec_helper"
require "rsip/registration/response_reader"

describe RSIP::Registration::ResponseReader do
  def response(status, headers = {})
    Struct.new(:status_code, :headers_by_key).new(
      status,
      lambda do |key|
        value = headers[key.to_s.downcase]
        next [] if value.nil?

        [Struct.new(:value).new(value)]
      end
    )
  end

  describe ".raw_headers" do
    it "passes the header key to a keyed adapter" do
      header = Struct.new(:value).new("300")
      headers = { "expires" => [header] }
      adapter = Object.new
      adapter.define_singleton_method(:headers_by_key) { |key| headers.fetch(key) }

      expect(described_class.raw_headers(adapter, "expires")).to eq([header])
    end

    it "passes the header key to a callable returned by the accessor" do
      adapter = response(200, "expires" => "300")

      expect(described_class.raw_headers(adapter, "expires").map(&:value)).to eq(["300"])
    end

    it "returns no headers when the accessor returns a non-callable" do
      adapter = Struct.new(:headers_by_key).new({ "expires" => "300" })

      expect(described_class.raw_headers(adapter, "expires")).to eq([])
    end

    it "propagates an argument error raised by a keyed adapter" do
      adapter = Object.new
      adapter.define_singleton_method(:headers_by_key) { |_key| raise ArgumentError, "header lookup failed" }

      expect { described_class.raw_headers(adapter, "expires") }
        .to raise_error(ArgumentError, "header lookup failed")
    end

    it "propagates a method error raised by the zero-arity accessor itself" do
      adapter = Object.new
      adapter.define_singleton_method(:headers_by_key) { raise NoMethodError, "header accessor failed" }

      expect { described_class.raw_headers(adapter, "expires") }
        .to raise_error(NoMethodError, /header accessor failed/)
    end

    it "propagates a method error raised by the callable adapter" do
      adapter = Struct.new(:headers_by_key).new(->(_key) { raise NoMethodError, "header lookup failed" })

      expect { described_class.raw_headers(adapter, "expires") }
        .to raise_error(NoMethodError, /header lookup failed/)
    end
  end

  describe ".challenge" do
    # RFC 3261 Section 22.1: a 401 carries WWW-Authenticate. RFC 3261
    # Section 22.3: a 407 carries Proxy-Authenticate. A response carrying both
    # must be answered with the header its status defines.
    it "reads WWW-Authenticate from a 401 that carries both headers" do
      subject = response(401, "www-authenticate" => "Digest realm=\"w\"",
                              "proxy-authenticate" => "Digest realm=\"p\"")

      expect(described_class.challenge(subject, :status => 401)).to eq("Digest realm=\"w\"")
    end

    it "reads Proxy-Authenticate from a 407 that carries both headers" do
      subject = response(407, "www-authenticate" => "Digest realm=\"w\"",
                              "proxy-authenticate" => "Digest realm=\"p\"")

      expect(described_class.challenge(subject, :status => 407)).to eq("Digest realm=\"p\"")
    end

    it "falls back to the other header when the preferred one is absent" do
      subject = response(407, "www-authenticate" => "Digest realm=\"w\"")

      expect(described_class.challenge(subject, :status => 407)).to eq("Digest realm=\"w\"")
    end
  end

  describe ".expires" do
    # RFC 3261 Section 10.2: the granted lifetime comes from Expires or from the
    # Contact expires parameter. A value that is not a number grants nothing, so
    # the default applies rather than reading as a zero lifetime.
    it "falls back to the default when Expires is not a number" do
      hint = described_class.expires(response(200, "expires" => "soon"),
                                     :default => 3600, :minimum => 60)

      expect(hint.value).to eq(3600)
      expect(hint.short).to eq(false)
    end

    it "reads a numeric Expires header" do
      hint = described_class.expires(response(200, "expires" => "300"),
                                     :default => 3600, :minimum => 60)

      expect(hint.value).to eq(300)
    end

    it "reads the Contact expires parameter" do
      contact = "<sip:alice@192.0.2.10>;expires=120"
      hint    = described_class.expires(response(200, "contact" => contact),
                                        :default => 3600, :minimum => 60)

      expect(hint.value).to eq(120)
    end

    it "ignores expires text in a quoted display name" do
      contact = "\"Alice;expires=0;\" <sip:alice@192.0.2.10>"
      subject = response(200, "contact" => contact, "expires" => "300")

      expect(described_class.expires_hint(subject, 3600)).to eq(300)
    end

    it "uses only the outer expires parameter of a name-addr Contact" do
      contact = "\"Alice > Example\" <sip:alice@192.0.2.10;expires=0;transport=tcp>;expires=120"
      subject = response(200, "contact" => contact, "expires" => "300")

      expect(described_class.expires_hint(subject, 3600)).to eq(120)
    end

    it "ignores expires text inside an invalid quoted expires value" do
      contact = "<sip:alice@192.0.2.10>;expires=\"invalid;expires=0;\""
      subject = response(200, "contact" => contact, "expires" => "300")

      expect(described_class.expires_hint(subject, 3600)).to eq(300)
    end

    %w[0oops 12.5 +12 -12].each do |invalid|
      it "falls back to Expires when the Contact expires value is #{invalid.inspect}" do
        contact = "<sip:alice@192.0.2.10>;expires=#{invalid};q=1"
        subject = response(200, "contact" => contact, "expires" => "  30  ")
        hint = described_class.expires(subject, :default => 3600, :minimum => 60)

        expect(hint).to have_attributes(:value => 30, :short => true)
        expect(described_class.expires_hint(subject, 3600)).to eq(30)
      end
    end

    it "uses the default when Expires begins with digits but is not delta-seconds" do
      subject = response(200, "expires" => "0seconds")
      hint = described_class.expires(subject, :default => 3600, :minimum => 60)

      expect(hint).to have_attributes(:value => 3600, :short => false)
      expect(described_class.expires_hint(subject, 3600)).to eq(3600)
    end

    it "uses a short Contact grant instead of Expires without increasing it" do
      contact = "<sip:alice@192.0.2.10>;expires=15; q=1"
      subject = response(200, "contact" => contact, "expires" => "300")
      hint = described_class.expires(subject, :default => 3600, :minimum => 60)

      expect(hint).to have_attributes(:value => 15, :short => true)
      expect(described_class.expires_hint(subject, 3600)).to eq(15)
    end

    it "honors zero on the selected Contact even when Expires supplies a nonzero value" do
      contact = "<sip:alice@192.0.2.10>;expires=0"
      subject = response(200, "contact" => contact, "expires" => "300")
      hint = described_class.expires(subject, :default => 3600, :minimum => 60)

      expect(hint).to have_attributes(:value => 0, :short => false)
      expect(described_class.expires_hint(subject, 3600)).to eq(0)
    end

    it "honors zero in Expires" do
      subject = response(200, "expires" => "0")
      hint = described_class.expires(subject, :default => 3600, :minimum => 60)

      expect(hint).to have_attributes(:value => 0, :short => false)
      expect(described_class.expires_hint(subject, 3600)).to eq(0)
    end

    # RFC 3261 Section 10.2.1.1: a 200 to a refresh may list the AOR's other
    # bindings, so a lifetime granted to one of them never applies to this client.
    it "reads only the configured contact when the response lists several bindings" do
      subject = response(200, "contact" => "<sip:bob@ua.example.com>;expires=3600, " \
                                          "<sip:alice@ua.example.com>;expires=30",
                              "expires" => "3600")

      expect(described_class.expires_hint(subject, 60, :contact => "sip:alice@ua.example.com")).to eq(30)
      expect(described_class.expires_hint(subject, 60, :contact => "SIP:alice@UA.example.com:5060")).to eq(30)
      expect(described_class.expires_hint(subject, 60, :contact => "sip:carol@ua.example.com")).to eq(3600)
    end

    it "selects the real identity over a decoy carrying another reg-id" do
      subject = response(200, "contact" => "<sip:alice@ua.example.com>;+sip.instance=\"<urn:uuid:1>\";" \
                                          "reg-id=1;expires=3600, <sip:alice@ua.example.com>;" \
                                          "+sip.instance=\"<urn:uuid:1>\";reg-id=2;expires=5")
      address = { :sip_instance => "urn:uuid:1", :reg_id => 2 }

      expect(described_class.expires_hint(subject, 60, **address)).to eq(5)
      expect(described_class.expires_hint(subject, 60, :sip_instance => "urn:uuid:1", :reg_id => 3)).to eq(60)
      expect(described_class.expires_hint(subject, 60, :sip_instance => "urn:uuid:2", :reg_id => 1)).to eq(60)
    end
  end
end
