require "spec_helper"

include RSIP::Message

describe RSIP::Message::ResourcePriorityHelper do
  def parse_request(headers = [])
    raw = +"INVITE sip:bob@example.com SIP/2.0\r\n"
    raw << "From: <sip:alice@example.com>;tag=a1\r\n"
    raw << "To: <sip:bob@example.com>\r\n"
    raw << "Call-ID: resource-priority@example.com\r\n"
    raw << "CSeq: 1 INVITE\r\n"
    headers.each { |header| raw << "#{header}\r\n" }
    raw << "Content-Length: 0\r\n\r\n"
    RSIP::Message.parse(raw)
  end

  describe ".values and .namespaces" do
    # RFC 4412 Section 3.1: r-value = namespace "." r-priority, and the values may
    # be split across comma lists and repeated header fields.
    it "reads every r-value in lowercase across header lines" do
      request = parse_request(
        [
          "Resource-Priority: dsn.flash, wps.3",
          "Resource-Priority: ETS.0"
        ]
      )

      expect(ResourcePriorityHelper.values(request)).to eq(["dsn.flash", "wps.3", "ets.0"])
      expect(ResourcePriorityHelper.namespaces(request)).to eq(%w[dsn wps ets])
    end
  end

  describe ".valid?" do
    # RFC 4412 Section 3.1: r-value = namespace "." r-priority with token-nodot
    # parts, and a namespace MUST NOT appear more than once in the same message.
    it "accepts distinct well-formed namespaces" do
      request = parse_request(["Resource-Priority: dsn.flash, wps.3"])

      expect(ResourcePriorityHelper.valid?(request)).to eq(true)
    end

    it "rejects a repeated namespace in any case" do
      request = parse_request(["Resource-Priority: dsn.flash", "Resource-Priority: DSN.routine"])

      expect(ResourcePriorityHelper.valid?(request)).to eq(false)
    end

    it "rejects an r-value without a namespace separator" do
      request = parse_request(["Resource-Priority: dsn"])

      expect(ResourcePriorityHelper.valid?(request)).to eq(false)
    end

    # An absent header field is not a malformed one, so validity is vacuous.
    it "treats an absent header field as valid" do
      request = parse_request

      expect(ResourcePriorityHelper.valid?(request)).to eq(true)
    end
  end

  describe ".rejection_required?" do
    # RFC 4412 Section 4.6.2: with the 'resource-priority' option tag in Require,
    # an actor that understands none of the values MUST reject with 417. Without
    # the option tag it processes the request at default priority.
    it "requires rejection only with the option tag and no shared namespace" do
      tolerant = parse_request(["Resource-Priority: dsn.flash"])
      strict = parse_request(["Require: resource-priority", "Resource-Priority: dsn.flash"])

      expect(ResourcePriorityHelper.rejection_required?(tolerant, ["wps"])).to eq(false)
      expect(ResourcePriorityHelper.rejection_required?(strict, ["wps"])).to eq(true)
      expect(ResourcePriorityHelper.rejection_required?(strict, ["dsn"])).to eq(false)
    end

    # RFC 4412 Section 4.6.2: the option tag may arrive in Require or in
    # Proxy-Require, and either one makes the 417 mandatory.
    it "requires rejection when the option tag arrives in Proxy-Require" do
      proxy_strict = parse_request(["Proxy-Require: resource-priority", "Resource-Priority: dsn.flash"])

      expect(ResourcePriorityHelper.rejection_required?(proxy_strict, ["wps"])).to eq(true)
    end
  end

  describe ".add_accept_priorities" do
    # RFC 4412 Section 3.2: Accept-Resource-Priority enumerates the r-values the
    # responder will process, as a comma-separated list.
    it "appends an Accept-Resource-Priority header with the given values" do
      headers = []

      ResourcePriorityHelper.add_accept_priorities(headers, ["DSN.flash", "wps.3"])

      expect(headers.first.value).to eq("dsn.flash, wps.3")
    end
  end
end
