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
require "rsip/agent"

RSpec.describe RSIP::Agent::Identity::CredentialFetcher do
  let(:fetcher) { described_class.new }

  def build_cert(cert_key, subject_name, issuer_name, ca: false, not_after: Time.now + 3600)
    cert = OpenSSL::X509::Certificate.new
    cert.version = 2
    cert.serial = rand(2**32)
    cert.subject = OpenSSL::X509::Name.parse(subject_name)
    cert.issuer = OpenSSL::X509::Name.parse(issuer_name)
    cert.public_key = cert_key
    cert.not_before = Time.now - 3600
    cert.not_after = not_after
    if ca
      ef = OpenSSL::X509::ExtensionFactory.new
      ef.subject_certificate = cert
      ef.issuer_certificate = cert
      cert.add_extension(ef.create_ext("basicConstraints", "CA:TRUE"))
    end
    cert.sign(cert_key, OpenSSL::Digest.new("SHA256"))
    cert
  end

  describe "#fetch URL validation" do
    it "rejects non-HTTPS URLs" do
      expect do
        fetcher.fetch("http://certs.example.com/spc.pem")
      end.to raise_error(RSIP::SIPError, /must be HTTPS/)
    end

    it "rejects non-443 ports" do
      expect do
        fetcher.fetch("https://certs.example.com:8443/spc.pem")
      end.to raise_error(RSIP::SIPError, /port must be 443/)
    end
  end

  describe "#_order_chain" do
    it "orders a multi-intermediate chain leaf-first by issuer relationship" do
      root_key = OpenSSL::PKey::EC.generate("prime256v1")
      int_a_key = OpenSSL::PKey::EC.generate("prime256v1")
      int_b_key = OpenSSL::PKey::EC.generate("prime256v1")
      leaf_key = OpenSSL::PKey::EC.generate("prime256v1")

      root = build_cert(root_key, "/CN=Root", "/CN=Root", :ca => true)
      int_a = build_cert(int_a_key, "/CN=Aaa", "/CN=Root", :ca => true)
      int_b = build_cert(int_b_key, "/CN=Bbb", "/CN=Aaa", :ca => true)
      leaf = build_cert(leaf_key, "/CN=Leaf", "/CN=Bbb")

      ordered = fetcher.send(:_order_chain, [root, leaf, int_b, int_a])

      # Alphabetical subject sorting would yield Aaa, Bbb, Leaf, Root.
      expect(ordered.map { |c| c.subject.to_a.assoc("CN")[1] }).to eq(%w[Leaf Bbb Aaa Root])
    end

    it "keeps a self-signed solo certificate as the chain" do
      key = OpenSSL::PKey::EC.generate("prime256v1")
      solo = build_cert(key, "/CN=Solo", "/CN=Solo")

      ordered = fetcher.send(:_order_chain, [solo])

      expect(ordered.map(&:subject)).to eq([solo.subject])
    end

    it "deduplicates certificates by fingerprint" do
      key = OpenSSL::PKey::EC.generate("prime256v1")
      leaf = build_cert(key, "/CN=Leaf", "/CN=Root")

      ordered = fetcher.send(:_order_chain, [leaf, OpenSSL::X509::Certificate.new(leaf.to_pem)])

      expect(ordered.length).to eq(1)
    end
  end

  describe "cache bounding" do
    it "does not grow unboundedly across many distinct URLs" do
      bundle = described_class::CredentialBundle.new(
        :certificate_chain_pem => "x" * 100,
        :revocation_status => nil
      )
      cache = fetcher.instance_variable_get(:@cache)
      mutex = fetcher.instance_variable_get(:@cache_mutex)

      (described_class::MAX_CACHE_ENTRIES + 50).times do |i|
        fetcher.send(:_cache_set, "https://c#{i}.example.com/p.pem", bundle, Time.now + 60)
      end

      expect(cache.size).to be <= described_class::MAX_CACHE_ENTRIES
    end

    it "drops expired entries on prune" do
      bundle = described_class::CredentialBundle.new(
        :certificate_chain_pem => "x",
        :revocation_status => nil
      )
      cache = fetcher.instance_variable_get(:@cache)

      fetcher.send(:_cache_set, "https://stale.example.com/p.pem", bundle, Time.now - 10)
      fetcher.send(:_cache_set, "https://fresh.example.com/p.pem", bundle, Time.now + 60)

      expect(cache.size).to eq(1)
      expect(cache.keys.first).to eq("https://fresh.example.com/p.pem")
    end
  end

  describe "revocation policy" do
    let(:no_endpoint_cert) { build_cert(OpenSSL::PKey::EC.generate("prime256v1"), "/CN=NoRevoc", "/CN=NoRevoc") }

    it "raises for hard_fail when no revocation status is available" do
      hard = described_class.new(:revocation_policy => :hard_fail)

      expect do
        hard.send(:_fetch_revocation, no_endpoint_cert, nil, "certs.example.com", Time.now)
      end.to raise_error(RSIP::SIPError, /revocation status is unavailable/)
    end

    it "returns an unknown status for soft_fail" do
      soft = described_class.new(:revocation_policy => :soft_fail)

      status = soft.send(:_fetch_revocation, no_endpoint_cert, nil, "certs.example.com", Time.now)

      expect(status.status).to eq(:unknown)
    end

    it "returns nil for disabled" do
      disabled = described_class.new(:revocation_policy => :disabled)

      status = disabled.send(:_fetch_revocation, no_endpoint_cert, nil, "certs.example.com", Time.now)

      expect(status).to be_nil
    end
  end
end
