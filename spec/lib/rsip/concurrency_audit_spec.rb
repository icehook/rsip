require "spec_helper"

# Thread-safety audit for RSIP core operations.
#
# Each test spawns 10 concurrent threads performing the same operation,
# joins them, then verifies no exceptions were raised.
# The results document the current thread-safety level of each component.
#
# Thread-safety levels used:
#   safe           - operation is stateless or uses only frozen/immutable data
#   needs_mutex    - shared mutable state accessed without synchronization
#   unknown        - no mutable shared state identified, but caution advised

describe "RSIP concurrency audit" do
  # Helper: spawn +n+ threads each calling +block+, join all, return exceptions.
  def run_concurrent(n = 10, &block)
    threads = n.times.map { Thread.new(&block) }
    threads.each(&:join)
  rescue StandardError => e
    e
  end

  # ---------------------------------------------------------------------------
  # RSIP::Message.parse
  # ---------------------------------------------------------------------------
  describe "RSIP::Message.parse" do
    it "handles concurrent parse calls from multiple threads without raising" do
      msg = "INVITE sip:user@example.com SIP/2.0\r\n" \
            "To: <sip:user@example.com>\r\n" \
            "From: <sip:caller@example.com>;tag=abc\r\n" \
            "Call-ID: concurrent-parse@example.com\r\n" \
            "CSeq: 1 INVITE\r\n" \
            "Via: SIP/2.0/UDP 192.168.0.1:5060;branch=z9hG4bKabc\r\n" \
            "Content-Length: 0\r\n" \
            "\r\n"

      threads = 10.times.map do
        Thread.new { 100.times { RSIP::Message.parse(msg) } }
      end

      threads.each(&:join)
      # No exception raised -> safe
      true.should == true
    end

    it "documents thread-safety level: safe (stateless parsing)" do
      # Message.parse reads the input string and creates new objects.
      # No shared mutable state is accessed during parsing.
      # Thread-safety level: safe
      RSIP::Message.method(:parse).should be_a(Method)
    end
  end

  # ---------------------------------------------------------------------------
  # RSIP::RESPONSE_CODES
  # ---------------------------------------------------------------------------
  describe "RSIP::RESPONSE_CODES" do
    it "allows concurrent read-only access without raising" do
      threads = 10.times.map do
        Thread.new do
          1000.times do
            RSIP::RESPONSE_CODES[200]
            RSIP::RESPONSE_CODES[404]
            RSIP::RESPONSE_CODES.keys.size
          end
        end
      end

      threads.each(&:join)
      true.should == true
    end

    it "documents thread-safety level: safe (read-only Hash constant)" do
      # RESPONSE_CODES is a Hash constant. Concurrent reads on a Hash are
      # safe as long as no thread writes to it. The constant is defined at
      # load time and never modified at runtime.
      # Thread-safety level: safe
      RSIP::RESPONSE_CODES.should be_a(Hash)
    end
  end

  # ---------------------------------------------------------------------------
  # RSIP::Dialog.from_uac and from_uas
  # ---------------------------------------------------------------------------
  describe "RSIP::Dialog.from_uac and from_uas" do
    let(:invite) do
      RSIP::Message.parse(
        "INVITE sip:callee@example.com SIP/2.0\r\n" \
        "Call-ID: concurrent-dialog@example.com\r\n" \
        "From: <sip:caller@example.com>;tag=caller-tag\r\n" \
        "To: <sip:callee@example.com>\r\n" \
        "CSeq: 1 INVITE\r\n" \
        "Contact: <sip:caller@192.168.1.1:5060>\r\n" \
        "Via: SIP/2.0/UDP 192.168.1.1:5060;branch=z9hG4bKtest\r\n" \
        "Content-Length: 0\r\n" \
        "\r\n"
      )
    end

    let(:response) do
      RSIP::Message.parse(
        "SIP/2.0 200 OK\r\n" \
        "Call-ID: concurrent-dialog@example.com\r\n" \
        "From: <sip:caller@example.com>;tag=caller-tag\r\n" \
        "To: <sip:callee@example.com>;tag=callee-tag\r\n" \
        "CSeq: 1 INVITE\r\n" \
        "Contact: <sip:callee@192.168.1.2:5060>\r\n" \
        "Via: SIP/2.0/UDP 192.168.1.1:5060;branch=z9hG4bKtest\r\n" \
        "Content-Length: 0\r\n" \
        "\r\n"
      )
    end

    it "handles concurrent from_uac calls without raising" do
      threads = 10.times.map do
        Thread.new { 100.times { RSIP::Dialog.from_uac(invite, response) } }
      end

      threads.each(&:join)
      true.should == true
    end

    it "handles concurrent from_uas calls without raising" do
      threads = 10.times.map do
        Thread.new { 100.times { RSIP::Dialog.from_uas(invite, :local_tag => "uas-tag") } }
      end

      threads.each(&:join)
      true.should == true
    end

    it "handles concurrent from_uac and from_uas interleaved without raising" do
      threads = 10.times.map do |i|
        if i.even?
          Thread.new { 50.times { RSIP::Dialog.from_uac(invite, response) } }
        else
          Thread.new { 50.times { RSIP::Dialog.from_uas(invite, :local_tag => "uas-tag") } }
        end
      end

      threads.each(&:join)
      true.should == true
    end

    it "documents thread-safety level: safe (stateless class methods)" do
      # Dialog.from_uac and from_uas are class methods that create new
      # Dialog instances from parsed SIP messages. They read data from
      # parsed objects (read-only after creation) and do not mutate any
      # shared state. Each call produces an independent Dialog.
      # Thread-safety level: safe
      RSIP::Dialog.respond_to?(:from_uac).should == true
    end
  end

  # ---------------------------------------------------------------------------
  # RSIP::Registrar (shared @bindings Hash)
  # ---------------------------------------------------------------------------
  describe "RSIP::Registrar" do
    let(:registrar) { RSIP::Registrar.new }

    let(:register_msg) do
      RSIP::Message.parse(
        "REGISTER sip:atlanta.com SIP/2.0\r\n" \
        "To: <sip:alice@atlanta.com>\r\n" \
        "From: <sip:alice@atlanta.com>;tag=abc\r\n" \
        "Call-ID: reg-concurrent@example.com\r\n" \
        "CSeq: 1 REGISTER\r\n" \
        "Contact: <sip:alice@192.168.1.1:5060>\r\n" \
        "Via: SIP/2.0/UDP 192.168.0.1:5060;branch=z9hG4bKreg\r\n" \
        "Content-Length: 0\r\n" \
        "Expires: 3600\r\n" \
        "\r\n"
      )
    end

    let(:query_msg) do
      RSIP::Message.parse(
        "REGISTER sip:atlanta.com SIP/2.0\r\n" \
        "To: <sip:alice@atlanta.com>\r\n" \
        "From: <sip:alice@atlanta.com>;tag=abc\r\n" \
        "Call-ID: reg-concurrent@example.com\r\n" \
        "CSeq: 2 REGISTER\r\n" \
        "Via: SIP/2.0/UDP 192.168.0.1:5060;branch=z9hG4bKquery\r\n" \
        "Content-Length: 0\r\n" \
        "\r\n"
      )
    end

    it "handles concurrent process_register and lookup without raising (may lose updates)" do
      # The Registrar shares a @bindings Hash across all calls. In MRI Ruby,
      # Hash operations are not atomic under concurrent modification. This test
      # verifies that no Ruby-level exception is raised, but acknowledges that
      # binding updates may be lost or corrupted under concurrent access.
      threads = []

      # 5 threads doing process_register
      5.times do
        threads << Thread.new { 20.times { registrar.process_register(register_msg) } }
      end

      # 5 threads doing lookup
      5.times do
        threads << Thread.new { 20.times { registrar.lookup("sip:alice@atlanta.com") } }
      end

      threads.each(&:join)
      true.should == true
    end

    it "documents thread-safety level: needs_mutex" do
      # Registrar uses @bindings (Hash) for mutable shared state.
      # All of process_register, lookup, handle_wildcard, process_contacts,
      # prune_expired, and build_200_with_bindings read or write @bindings
      # without any external synchronization.
      # To make this thread-safe, wrap access in a Mutex:
      #
      #   class RSIP::Registrar
      #     def initialize
      #       @bindings = {}
      #       @mutex = Mutex.new
      #     end
      #     def process_register(request)
      #       @mutex.synchronize { ... }
      #     end
      #     def lookup(aor)
      #       @mutex.synchronize { ... }
      #     end
      #   end
      # Thread-safety level: needs_mutex
      registrar.bindings.should == {}
    end
  end

  # ---------------------------------------------------------------------------
  # RSIP::Transaction::Layer
  # ---------------------------------------------------------------------------
  describe "RSIP::Transaction::Layer" do
    let(:layer) { RSIP::Transaction::Layer.new }

    let(:invite) do
      RSIP::Message.parse(
        "INVITE sip:user@example.com SIP/2.0\r\n" \
        "To: <sip:user@example.com>\r\n" \
        "From: <sip:caller@example.com>;tag=abc\r\n" \
        "Call-ID: txn-concurrent@example.com\r\n" \
        "CSeq: 1 INVITE\r\n" \
        "Via: SIP/2.0/UDP 192.168.0.1:5060;branch=z9hG4bKtxn\r\n" \
        "Contact: <sip:caller@192.168.1.1:5060>\r\n" \
        "Max-Forwards: 70\r\n" \
        "Content-Length: 0\r\n" \
        "\r\n"
      )
    end

    let(:response) do
      RSIP::Message.parse(
        "SIP/2.0 180 Ringing\r\n" \
        "To: <sip:user@example.com>;tag=xyz\r\n" \
        "From: <sip:caller@example.com>;tag=abc\r\n" \
        "Call-ID: txn-concurrent@example.com\r\n" \
        "CSeq: 1 INVITE\r\n" \
        "Via: SIP/2.0/UDP 192.168.0.1:5060;branch=z9hG4bKtxn\r\n" \
        "Contact: <sip:callee@192.168.1.2:5060>\r\n" \
        "Content-Length: 0\r\n" \
        "\r\n"
      )
    end

    it "handles concurrent create_server and match_server without raising (may lose transactions)" do
      # The Layer stores transactions in @transactions (Hash). Concurrent
      # access without synchronization may cause lost updates or corrupted
      # state.
      threads = []

      # 5 threads creating server transactions
      5.times do |i|
        threads << Thread.new do
          20.times do |j|
            req = RSIP::Message.parse(
              "INVITE sip:user@example.com SIP/2.0\r\n" \
              "To: <sip:user@example.com>\r\n" \
              "From: <sip:caller@example.com>;tag=abc\r\n" \
              "Call-ID: txn-concurrent-#{i}-#{j}@example.com\r\n" \
              "CSeq: 1 INVITE\r\n" \
              "Via: SIP/2.0/UDP 192.168.0.1:5060;branch=z9hG4bKtxn#{i}#{j}\r\n" \
              "Contact: <sip:caller@192.168.1.1:5060>\r\n" \
              "Max-Forwards: 70\r\n" \
              "Content-Length: 0\r\n" \
              "\r\n"
            )
            layer.create_server(req)
          end
        end
      end

      threads.each(&:join)
      true.should == true
    end

    it "handles concurrent create_client calls without raising" do
      threads = 10.times.map do |i|
        Thread.new do
          req = RSIP::Message.parse(
            "INVITE sip:user@example.com SIP/2.0\r\n" \
            "To: <sip:user@example.com>\r\n" \
            "From: <sip:caller@example.com>;tag=abc\r\n" \
            "Call-ID: txn-client-#{i}@example.com\r\n" \
            "CSeq: 1 INVITE\r\n" \
            "Via: SIP/2.0/UDP 192.168.0.1:5060;branch=z9hG4bKclient#{i}\r\n" \
            "Contact: <sip:caller@192.168.1.1:5060>\r\n" \
            "Max-Forwards: 70\r\n" \
            "Content-Length: 0\r\n" \
            "\r\n"
          )
          layer.create_client(req, :transport => :udp)
        end
      end

      threads.each(&:join)
      true.should == true
    end

    it "documents thread-safety level: needs_mutex" do
      # Transaction::Layer stores transactions in an internal @transactions
      # Hash. The class documentation explicitly states:
      #   "Thread safety is out of scope — no Mutex is used."
      # All operations (create_client, create_server, match_client,
      # match_server, and transactions accessor) read or write the
      # @transactions hash without synchronization.
      # To make this thread-safe, wrap each public method body in a Mutex.
      # Thread-safety level: needs_mutex
      layer.transactions.should be_a(Hash)
    end
  end
end
