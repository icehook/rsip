require "spec_helper"
require "openssl"
require "socket"
require "timeout"
require "rsip/transport"
require "rsip/transport/tcp"
require "rsip/transport/tls"

describe RSIP::Transport::TLS do
  # Self-signed certificate helpers
  let(:server_key) { OpenSSL::PKey::RSA.new(2048) }
  let(:server_cert) do
    cert = OpenSSL::X509::Certificate.new
    cert.subject = OpenSSL::X509::Name.parse("/C=US/O=RSIP Test/CN=127.0.0.1")
    cert.issuer = cert.subject
    cert.serial = 1
    cert.not_before = Time.now
    cert.not_after = Time.now + 3600
    cert.public_key = server_key.public_key
    ef = OpenSSL::X509::ExtensionFactory.new
    ef.subject_certificate = cert
    ef.issuer_certificate = cert
    cert.add_extension(ef.create_extension("basicConstraints", "CA:FALSE"))
    cert.sign(server_key, OpenSSL::Digest.new("SHA256"))
    cert
  end
  let(:ssl_server_ctx) do
    ctx = OpenSSL::SSL::SSLContext.new
    ctx.cert = server_cert
    ctx.key = server_key
    ctx.verify_mode = OpenSSL::SSL::VERIFY_NONE
    ctx
  end

  let(:client_ctx) do
    ctx = OpenSSL::SSL::SSLContext.new
    ctx.verify_mode = OpenSSL::SSL::VERIFY_NONE
    ctx
  end

  it "inherits TCP connection pooling" do
    fake_socket = Object.new
    calls = 0
    connector = lambda do |_host, _port|
      calls += 1
      fake_socket
    end

    transport = RSIP::Transport::TLS.new(:connector => connector, :ssl_context => client_ctx)

    a = transport.connect("127.0.0.1", 5061)
    b = transport.connect("127.0.0.1", 5061)

    a.should equal(b)
    calls.should == 1
  end

  it "sends and receives SIP over TLS via a live server" do
    tcp_server = TCPServer.new("127.0.0.1", 0)
    port = tcp_server.addr[1]
    received = nil

    ssl_server = OpenSSL::SSL::SSLServer.new(tcp_server, ssl_server_ctx)

    server_thread = Thread.new do
      client = ssl_server.accept
      received = client.readpartial(4096)
      client.close
      ssl_server.close
    end

    begin
      transport = RSIP::Transport::TLS.new(:ssl_context => client_ctx)
      payload = "INVITE sip:bob@example.com SIP/2.0\r\nContent-Length: 0\r\n\r\n"
      socket = transport.send_message(payload, "127.0.0.1", port)
      transport.close_all
      socket.to_io.should be_closed

      Timeout.timeout(2) { server_thread.join }
      received.should == payload
    ensure
      begin
        tcp_server.close
      rescue StandardError
        nil
      end
      begin
        ssl_server.close
      rescue StandardError
        nil
      end
      server_thread.kill if server_thread.alive?
    end
  end

  [:connect, :post_connection_check].each do |failure|
    it "closes the underlying TCP socket when #{failure} fails" do
      raw, writer = IO.pipe
      ssl = double(:connect => nil, :post_connection_check => nil)
      ssl.stub(:hostname=)
      ssl.stub(:sync_close=)
      ssl.stub(failure).and_raise(OpenSSL::SSL::SSLError, "TLS connection failed")
      TCPSocket.stub(:new).and_return(raw)
      OpenSSL::SSL::SSLSocket.stub(:new).and_return(ssl)

      transport = described_class.new
      -> { transport.connect("proxy.example.com", 5061) }
        .should raise_error(OpenSSL::SSL::SSLError, "TLS connection failed")
      raw.should be_closed
    ensure
      raw.close unless raw.closed?
      writer.close
    end
  end

  it "defaults to VERIFY_PEER on the SSL context" do
    transport = RSIP::Transport::TLS.new
    ctx = transport.instance_variable_get(:@ssl_context)
    ctx.verify_mode.should == OpenSSL::SSL::VERIFY_PEER
  end

  it "accepts a custom :ssl_context option" do
    custom_ctx = OpenSSL::SSL::SSLContext.new
    custom_ctx.verify_mode = OpenSSL::SSL::VERIFY_NONE
    transport = RSIP::Transport::TLS.new(:ssl_context => custom_ctx)
    ctx = transport.instance_variable_get(:@ssl_context)
    ctx.should equal(custom_ctx)
    ctx.verify_mode.should == OpenSSL::SSL::VERIFY_NONE
  end

  it "inherits TCP message framing via receive_message" do
    message = "SIP/2.0 200 OK\r\nContent-Length: 5\r\n\r\nhello"
    fake_socket = Class.new do
      def initialize(chunks)
        @chunks = chunks
      end

      def readpartial(_size)
        raise EOFError if @chunks.empty?

        @chunks.shift
      end
    end.new([message[0, 10], message[10, 12], message[22..-1]])

    transport = RSIP::Transport::TLS.new(:ssl_context => client_ctx)
    parsed = transport.receive_message(fake_socket)
    parsed.should == message
  end

  it "loads without NameError from a fresh require" do
    result = `#{RbConfig.ruby} -Ilib -e "require 'rsip'; require 'rsip/transport'; require 'rsip/transport/tcp'; require 'rsip/transport/tls'; puts RSIP::Transport::TLS.new.class" 2>/dev/null`
    result.strip.should == "RSIP::Transport::TLS"
  end
  it "raises SSLError when hostname does not match the certificate" do
    bad_key = OpenSSL::PKey::RSA.new(2048)
    bad_cert = OpenSSL::X509::Certificate.new
    bad_cert.subject = OpenSSL::X509::Name.parse("/C=US/O=RSIP Test/CN=wrong.example.com")
    bad_cert.issuer = bad_cert.subject
    bad_cert.serial = 2
    bad_cert.not_before = Time.now
    bad_cert.not_after = Time.now + 3600
    bad_cert.public_key = bad_key.public_key
    ef = OpenSSL::X509::ExtensionFactory.new
    ef.subject_certificate = bad_cert
    ef.issuer_certificate = bad_cert
    bad_cert.add_extension(ef.create_extension("basicConstraints", "CA:FALSE"))
    bad_cert.sign(bad_key, OpenSSL::Digest.new("SHA256"))

    bad_server_ctx = OpenSSL::SSL::SSLContext.new
    bad_server_ctx.cert = bad_cert
    bad_server_ctx.key = bad_key
    bad_server_ctx.verify_mode = OpenSSL::SSL::VERIFY_NONE

    tcp_server = TCPServer.new("127.0.0.1", 0)
    port = tcp_server.addr[1]

    ssl_server = OpenSSL::SSL::SSLServer.new(tcp_server, bad_server_ctx)
    server_thread = Thread.new do
      c = ssl_server.accept
      c.close
      ssl_server.close
    end

    # Client context that trusts the self-signed cert but disables
    # automatic hostname verification so post_connection_check catches it.
    client_verify_ctx = OpenSSL::SSL::SSLContext.new
    client_verify_ctx.verify_mode = OpenSSL::SSL::VERIFY_PEER
    client_verify_ctx.cert_store = OpenSSL::X509::Store.new
    client_verify_ctx.cert_store.add_cert(bad_cert)
    client_verify_ctx.verify_hostname = false

    begin
      transport = RSIP::Transport::TLS.new(:ssl_context => client_verify_ctx)
      -> { transport.connect("127.0.0.1", port) }.should raise_error(OpenSSL::SSL::SSLError)
    ensure
      begin
        tcp_server.close
      rescue StandardError
        nil
      end
      begin
        ssl_server.close
      rescue StandardError
        nil
      end
      server_thread.kill if server_thread.alive?
    end
  end
end
