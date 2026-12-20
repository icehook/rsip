require "spec_helper"

RSpec.describe RSIP::Registrar do
  let(:registrar) { described_class.new }

  # ---------------------------------------------------------------------------
  # Raw message helpers
  # ---------------------------------------------------------------------------

  let(:register_msg) do
    [
      "REGISTER sip:atlanta.com SIP/2.0",
      "Via: SIP/2.0/UDP pc33.atlanta.com;branch=z9hG4bKnashds8",
      "Max-Forwards: 70",
      "To: Alice <sip:alice@atlanta.com>",
      "From: Alice <sip:alice@atlanta.com>;tag=1928301774",
      "Call-ID: 843817637684230@998sdasdh09",
      "CSeq: 1826 REGISTER",
      "Contact: <sip:alice@pc33.atlanta.com>",
      "Expires: 3600",
      "Content-Length: 0",
      "",
      ""
    ].join("\r\n")
  end

  let(:register_no_contact_msg) do
    [
      "REGISTER sip:atlanta.com SIP/2.0",
      "Via: SIP/2.0/UDP pc33.atlanta.com;branch=z9hG4bKnashds8",
      "Max-Forwards: 70",
      "To: Alice <sip:alice@atlanta.com>",
      "From: Alice <sip:alice@atlanta.com>;tag=1928301774",
      "Call-ID: 843817637684230@998sdasdh09",
      "CSeq: 1826 REGISTER",
      "Content-Length: 0",
      "",
      ""
    ].join("\r\n")
  end

  let(:register_wildcard_msg) do
    [
      "REGISTER sip:atlanta.com SIP/2.0",
      "Via: SIP/2.0/UDP pc33.atlanta.com;branch=z9hG4bKnashds8",
      "Max-Forwards: 70",
      "To: Alice <sip:alice@atlanta.com>",
      "From: Alice <sip:alice@atlanta.com>;tag=1928301774",
      "Call-ID: 843817637684230@998sdasdh09",
      "CSeq: 1827 REGISTER",
      "Contact: *",
      "Expires: 0",
      "Content-Length: 0",
      "",
      ""
    ].join("\r\n")
  end

  let(:register_short_expires_msg) do
    [
      "REGISTER sip:atlanta.com SIP/2.0",
      "Via: SIP/2.0/UDP pc33.atlanta.com;branch=z9hG4bKnashds8",
      "Max-Forwards: 70",
      "To: Alice <sip:alice@atlanta.com>",
      "From: Alice <sip:alice@atlanta.com>;tag=1928301774",
      "Call-ID: 843817637684230@998sdasdh09",
      "CSeq: 1826 REGISTER",
      "Contact: <sip:alice@pc33.atlanta.com>",
      "Expires: 10",
      "Content-Length: 0",
      "",
      ""
    ].join("\r\n")
  end

  let(:register_refresh_msg) do
    [
      "REGISTER sip:atlanta.com SIP/2.0",
      "Via: SIP/2.0/UDP pc33.atlanta.com;branch=z9hG4bKnashds8",
      "Max-Forwards: 70",
      "To: Alice <sip:alice@atlanta.com>",
      "From: Alice <sip:alice@atlanta.com>;tag=1928301774",
      "Call-ID: 843817637684230@998sdasdh09",
      "CSeq: 1827 REGISTER",
      "Contact: <sip:alice@pc33.atlanta.com>",
      "Expires: 3600",
      "Content-Length: 0",
      "",
      ""
    ].join("\r\n")
  end

  let(:register_remove_msg) do
    [
      "REGISTER sip:atlanta.com SIP/2.0",
      "Via: SIP/2.0/UDP pc33.atlanta.com;branch=z9hG4bKnashds8",
      "Max-Forwards: 70",
      "To: Alice <sip:alice@atlanta.com>",
      "From: Alice <sip:alice@atlanta.com>;tag=1928301774",
      "Call-ID: 843817637684230@998sdasdh09",
      "CSeq: 1827 REGISTER",
      "Contact: <sip:alice@pc33.atlanta.com>",
      "Expires: 0",
      "Content-Length: 0",
      "",
      ""
    ].join("\r\n")
  end

  let(:alice_aor) { "sip:alice@atlanta.com" }

  def parse(raw)
    RSIP::Message.parse(raw)
  end

  # ---------------------------------------------------------------------------
  # #process_register
  # ---------------------------------------------------------------------------

  describe "#process_register" do
    context "with a valid REGISTER request" do
      it "returns a 200 OK response" do
        response = registrar.process_register(parse(register_msg))
        expect(response.status_code).to eq(200)
      end

      it "returns a SIPResponse instance" do
        response = registrar.process_register(parse(register_msg))
        expect(response).to be_a(RSIP::Message::SIPResponse)
      end

      it "includes a Contact header with the registered binding in the response" do
        response = registrar.process_register(parse(register_msg))
        contact_headers = response.headers_by_key("contact")
        expect(contact_headers).not_to be_empty
        expect(contact_headers.first.value).to include("sip:alice@pc33.atlanta.com")
      end
    end

    context "with no Contact header (binding query)" do
      before { registrar.process_register(parse(register_msg)) }

      it "returns 200 OK with current bindings without modifying them" do
        response = registrar.process_register(parse(register_no_contact_msg))
        expect(response.status_code).to eq(200)
        contact_headers = response.headers_by_key("contact")
        expect(contact_headers).not_to be_empty
        expect(contact_headers.first.value).to include("sip:alice@pc33.atlanta.com")
      end
    end

    context "with Contact: * and Expires: 0 (remove all bindings)" do
      before { registrar.process_register(parse(register_msg)) }

      it "returns 200 OK" do
        response = registrar.process_register(parse(register_wildcard_msg))
        expect(response.status_code).to eq(200)
      end

      it "removes all bindings for the AOR" do
        registrar.process_register(parse(register_wildcard_msg))
        expect(registrar.lookup(alice_aor)).to be_empty
      end

      it "returns no Contact headers in the response after de-registration" do
        response = registrar.process_register(parse(register_wildcard_msg))
        expect(response.headers_by_key("contact")).to be_empty
      end
    end

    context "with Expires below MIN_EXPIRES" do
      it "returns 423 Interval Too Brief" do
        response = registrar.process_register(parse(register_short_expires_msg))
        expect(response.status_code).to eq(423)
      end

      it "includes a Min-Expires header in the 423 response" do
        response = registrar.process_register(parse(register_short_expires_msg))
        min_expires_headers = response.headers_by_key("min-expires")
        expect(min_expires_headers).not_to be_empty
        expect(min_expires_headers.first.value.strip).to eq(described_class::MIN_EXPIRES.to_s)
      end
    end

    context "when the same contact re-registers (refresh)" do
      it "returns 200 OK on refresh" do
        registrar.process_register(parse(register_msg))
        response = registrar.process_register(parse(register_refresh_msg))
        expect(response.status_code).to eq(200)
      end

      it "does not create duplicate bindings" do
        registrar.process_register(parse(register_msg))
        registrar.process_register(parse(register_refresh_msg))
        expect(registrar.lookup(alice_aor).size).to eq(1)
      end

      it "updates the expiry on refresh" do
        registrar.process_register(parse(register_msg))
        before_refresh = registrar.lookup(alice_aor).first[:expires_at]

        # Sleep 1 second so the refreshed expires_at is measurably later.
        sleep(1)
        registrar.process_register(parse(register_refresh_msg))

        after_refresh = registrar.lookup(alice_aor).first[:expires_at]
        expect(after_refresh).to be > before_refresh
      end
    end
  end

  # ---------------------------------------------------------------------------
  # #lookup
  # ---------------------------------------------------------------------------

  describe "#lookup" do
    it "returns an empty array when no bindings exist for the AOR" do
      expect(registrar.lookup(alice_aor)).to eq([])
    end

    it "returns 1 binding after a successful registration" do
      registrar.process_register(parse(register_msg))
      expect(registrar.lookup(alice_aor).size).to eq(1)
    end

    it "returns a binding with the expected contact URI" do
      registrar.process_register(parse(register_msg))
      binding = registrar.lookup(alice_aor).first
      expect(binding[:contact]).to eq("sip:alice@pc33.atlanta.com")
    end

    it "returns a binding with :expires_at set in the future" do
      registrar.process_register(parse(register_msg))
      binding = registrar.lookup(alice_aor).first
      expect(binding[:expires_at]).to be > Time.now
    end

    it "returns a binding with the correct :call_id" do
      registrar.process_register(parse(register_msg))
      binding = registrar.lookup(alice_aor).first
      expect(binding[:call_id]).to eq("843817637684230@998sdasdh09")
    end

    it "returns empty after Expires: 0 REGISTER removes the binding" do
      registrar.process_register(parse(register_msg))
      registrar.process_register(parse(register_remove_msg))
      expect(registrar.lookup(alice_aor)).to be_empty
    end
  end

  # RFC 3327 Section 5.3: the registrar builds an ordered path vector from the
  # Path header field values, stores it with the binding, and copies those
  # values into a Path header field in the successful response.
  describe "Path handling" do
    let(:register_with_path_msg) do
      [
        "REGISTER sip:atlanta.com SIP/2.0",
        "Via: SIP/2.0/UDP pc33.atlanta.com;branch=z9hG4bKnashds9",
        "Max-Forwards: 70",
        "To: Alice <sip:alice@atlanta.com>",
        "From: Alice <sip:alice@atlanta.com>;tag=1928301774",
        "Call-ID: path-register@example.com",
        "CSeq: 1828 REGISTER",
        "Contact: <sip:alice@pc33.atlanta.com>",
        "Supported: path",
        "Path: <sip:p1.example.com;lr>, <sip:p2.example.com;lr>",
        "Expires: 3600",
        "Content-Length: 0",
        "",
        ""
      ].join("\r\n")
    end

    it "stores the path vector on the binding in header order" do
      registrar.process_register(parse(register_with_path_msg))
      binding = registrar.lookup(alice_aor).first

      expect(binding[:path]).to eq(["sip:p1.example.com;lr", "sip:p2.example.com;lr"])
    end

    it "reflects the path vector in the 200 response" do
      response = registrar.process_register(parse(register_with_path_msg))
      path_header = response.headers_by_key("path").first

      expect(path_header.value).to eq("<sip:p1.example.com;lr>, <sip:p2.example.com;lr>")
    end

    it "sends no Path header when the request carries none" do
      response = registrar.process_register(parse(register_msg))

      expect(response.headers_by_key("path")).to be_empty
    end
  end
end
