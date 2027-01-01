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

  describe "credential DNS address policy" do
    let(:host) { "certs.example.test" }

    it "rejects reserved IPv4, IPv6, and IPv4-mapped answers" do
      reserved_addresses = %w[
        169.254.169.254 :: ::1 fc00::1 fe80::1 ff02::1 2001:db8::1 2002::1
        3fff::1 64:ff9b::c000:201 ::ffff:192.0.2.1 ::ffff:a00:1
      ]

      reserved_addresses.each do |address|
        allow(Resolv).to receive(:getaddresses).with(host).and_return(["8.8.8.8", address])

        expect { fetcher.send(:_resolve_pinned, host) }
          .to raise_error(RSIP::SIPError, /reserved\/private address/)
      end
    end

    it "accepts public IPv6 and IPv4-mapped public answers" do
      %w[2606:4700::1 ::ffff:8.8.8.8].each do |address|
        allow(Resolv).to receive(:getaddresses).with(host).and_return([address])

        expect(fetcher.send(:_resolve_pinned, host)).to eq(address)
      end
    end

    it "rejects a host whose answer set mixes a reserved mapped address with a public one" do
      allow(Resolv).to receive(:getaddresses).with(host).and_return(["8.8.8.8", "::ffff:a00:1"])

      expect { fetcher.send(:_resolve_pinned, host) }
        .to raise_error(RSIP::SIPError, /reserved\/private address/)
    end

    it "allows a reserved address only for an explicitly allowed DNS name" do
      allowed = described_class.new(:allowed_private_hosts => [host])
      allow(Resolv).to receive(:getaddresses).with(host).and_return(["fd00::1"])

      expect(allowed.send(:_resolve_pinned, host)).to eq("fd00::1")
    end
  end

  describe "credential response streaming" do
    let(:host) { "certs.example.test" }
    let(:http) { instance_double(Net::HTTP, :set_debug_output => nil) }
    let(:response) { Net::HTTPOK.new("1.1", "200", "OK") }

    before do
      allow(Resolv).to receive(:getaddresses).with(host).and_return(["8.8.8.8"])
      allow(Net::HTTP).to receive(:start).and_yield(http)
      allow(http).to receive(:request) do |_request, &block|
        block ? block.call(response) : response
      end
    end

    it "accepts a certificate body exactly at the byte limit" do
      body = build_cert(OpenSSL::PKey::EC.generate("prime256v1"), "/CN=Leaf", "/CN=Leaf").to_pem
      fetcher = described_class.new(:max_bytes => body.bytesize, :revocation_policy => :disabled)
      response["Content-Type"] = "application/x-pem-file"
      allow(response).to receive(:read_body).and_yield(body[0, 10]).and_yield(body[10..])

      expect(fetcher.fetch("https://#{host}/leaf.pem").certificate_chain_pem).to eq(body)
    end

    it "rejects an oversized declared body before reading a certificate response" do
      fetcher = described_class.new(:max_bytes => 3)
      response["Content-Type"] = "application/x-pem-file"
      response["Content-Length"] = "4"

      expect(response).not_to receive(:read_body)
      expect { fetcher.fetch("https://#{host}/leaf.pem") }
        .to raise_error(RSIP::SIPError, /maximum size/)
    end

    it "stops reading a chunked CRL body when it exceeds the limit" do
      fetcher = described_class.new(:max_bytes => 3)
      response["Content-Type"] = "application/pkix-crl"
      response["Transfer-Encoding"] = "chunked"
      consumed = []
      allow(response).to receive(:read_body) do |&consume|
        ["ab", "cd", "ef"].each do |chunk|
          consumed << chunk
          consume.call(chunk)
        end
      end

      expect { fetcher.send(:_query_crl, nil, "https://#{host}/list.crl", host, Time.now) }
        .to raise_error(RSIP::SIPError, /maximum size/)
      expect(consumed).to eq(%w[ab cd])
    end

    it "rejects an oversized OCSP response without a declared length" do
      fetcher = described_class.new(:max_bytes => 3)
      allow(response).to receive(:read_body).and_yield("ab").and_yield("cd")

      expect do
        fetcher.send(:_https_post_bytes, "8.8.8.8", host, "/ocsp", "request", "application/ocsp-request")
      end.to raise_error(RSIP::SIPError, /OCSP response body exceeds maximum size/)
    end

    it "rejects compressed responses before consuming body data" do
      response["Content-Type"] = "application/x-pem-file"
      response["Content-Encoding"] = "gzip"

      expect(response).not_to receive(:read_body)
      expect { fetcher.fetch("https://#{host}/leaf.pem") }
        .to raise_error(RSIP::SIPError, /compressed response/)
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
