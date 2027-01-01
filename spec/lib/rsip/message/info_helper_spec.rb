require "spec_helper"

include RSIP::Message

describe RSIP::Message::InfoHelper do
  # RFC 2976 Section 2.3: the INFO request MAY contain a message body.
  it "builds an INFO request without a body or Content-Type" do
    request = InfoHelper.build_info(
      "sip:bob@example.com",
      :from => "<sip:alice@example.com>;tag=a1",
      :to => "<sip:bob@example.com>",
      :call_id => "info@example.com",
      :cseq => 2
    )

    expect(request.method).to eq("INFO")
    expect(request.headers_by_key("content-type")).to be_empty
    expect(request.headers_by_key("content-length").first.value).to eq("0")
  end

  it "rejects a Content-Type carrying a line break" do
    expect do
      InfoHelper.build_info(
        "sip:bob@example.com",
        :from => "<sip:alice@example.com>;tag=a1",
        :to => "<sip:bob@example.com>",
        :call_id => "info@example.com",
        :cseq => 2,
        :body => "<dtmf/>",
        :content_type => "application/dtmf-relay\r\n charset=utf-8"
      )
    end.to raise_error(ArgumentError)
  end

  [nil, "", "text", "text/plain trailing text"].each do |content_type|
    it "requires a valid Content-Type for a body (given #{content_type.inspect})" do
      expect do
        InfoHelper.build_info(
          "sip:bob@example.com",
          :from => "<sip:alice@example.com>;tag=a1",
          :to => "<sip:bob@example.com>",
          :call_id => "info@example.com",
          :cseq => 2,
          :body => "<dtmf/>",
          :content_type => content_type
        )
      end.to raise_error(ArgumentError, /Content-Type/)
    end
  end

  it "carries the body and its Content-Type when given" do
    request = InfoHelper.build_info(
      "sip:bob@example.com",
      :from => "<sip:alice@example.com>;tag=a1",
      :to => "<sip:bob@example.com>",
      :call_id => "info@example.com",
      :cseq => 2,
      :body => "<dtmf/>",
      :content_type => "application/dtmf-relay; charset=utf-8"
    )

    expect(request.body).to eq("<dtmf/>")
    expect(request.headers_by_key("content-type").first.value).to eq("application/dtmf-relay; charset=utf-8")
  end
end

describe RSIP::Message::InfoHandler do
  def info_request(headers = [], body = "")
    raw = +"INFO sip:bob@example.com SIP/2.0\r\n"
    raw << "Via: SIP/2.0/UDP pc33.atlanta.com;branch=z9hG4bKnashds8\r\n"
    raw << "From: <sip:alice@example.com>;tag=a1\r\n"
    raw << "To: <sip:bob@example.com>\r\n"
    raw << "Call-ID: info-handler@example.com\r\n"
    raw << "CSeq: 2 INFO\r\n"
    headers.each { |header| raw << "#{header}\r\n" }
    raw << "Content-Length: #{body.bytesize}\r\n\r\n"
    raw << body
    RSIP::Message.parse(raw)
  end

  # RFC 2976 Section 2.2: a UAS MUST send a 481 when the INFO does not match any
  # existing call leg.
  it "answers 481 when no call leg matches" do
    response = InfoHandler.build_response(info_request, :call_exists => false)

    expect(response.status_code.to_i).to eq(481)
  end

  # RFC 2976 Section 2.2: a 200 OK MUST be sent for a bodyless INFO on an
  # existing call.
  it "answers 200 for a bodyless INFO on an existing call" do
    response = InfoHandler.build_response(info_request, :call_exists => true)

    expect(response.status_code.to_i).to eq(200)
  end

  # RFC 2976 Section 2.2: a body the server does not understand MUST draw a 415.
  it "answers 415 when the body type is not understood" do
    request = info_request(["Content-Type: application/unknown"], "payload")
    response = InfoHandler.build_response(
      request, :call_exists => true, :supported_content_types => ["application/dtmf-relay"]
    )

    expect(response.status_code.to_i).to eq(415)
  end

  it "answers 200 when the body type is understood" do
    request = info_request(["Content-Type: application/dtmf-relay"], "<dtmf/>")
    response = InfoHandler.build_response(
      request, :call_exists => true, :supported_content_types => ["application/dtmf-relay"]
    )

    expect(response.status_code.to_i).to eq(200)
  end
end
