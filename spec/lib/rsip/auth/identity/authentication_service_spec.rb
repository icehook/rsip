require "spec_helper"
require "base64"

RSpec.describe RSIP::Auth::Identity::AuthenticationService do
  let(:request) { RSIP::Message.parse(INVITE) }
  let(:ec_key) { OpenSSL::PKey::EC.generate("prime256v1") }
  let(:private_key_pem) { ec_key.to_pem }
  let(:certificate_url) { "https://certs.example.com/spc.pem" }
  let(:iat) { 1_700_000_000 }
  let(:origid) { "550e8400-e29b-41d4-a716-446655440000" }

  def sign_request(req = request, **options)
    described_class.sign(
      req,
      private_key_pem: private_key_pem,
      certificate_url: certificate_url,
      iat: iat,
      **options
    )
  end

  def decode_segment(segment)
    padding = "=" * ((4 - (segment.length % 4)) % 4)
    Base64.urlsafe_decode64("#{segment}#{padding}")
  end

  def token_from(signed_request)
    signed_request.headers_by_key("identity").first.parsed_value.object["token"]
  end

  def decode_header(token)
    MultiJson.load(decode_segment(token.split(".").fetch(0)))
  end

  def decode_payload(token)
    MultiJson.load(decode_segment(token.split(".").fetch(1)))
  end

  it "signs an INVITE with the SHAKEN profile" do
    signed = sign_request(profile: :shaken, attest: "A", origid: origid)
    token = token_from(signed)
    header = decode_header(token)
    payload = decode_payload(token)

    expect(signed.headers_by_key("identity").length).to eq(1)
    expect(token.split(".").length).to eq(3)
    expect(header).to include(
      "alg" => "ES256", "typ" => "passport", "ppt" => "shaken", "x5u" => certificate_url
    )
    expect(payload).to include(
      "attest" => "A", "origid" => origid, "iat" => iat
    )
  end

  it "does not mutate the original request" do
    original = request.serialize

    signed = sign_request(profile: :shaken, attest: "B", origid: origid)

    expect(request.serialize).to eq(original)
    expect(request.headers_by_key("identity")).to be_empty
    expect(signed).not_to equal(request)
  end

  it "removes a pre-existing Identity header" do
    with_identity = RSIP::Message.parse(
      INVITE.sub("\r\n\r\n", "\r\nIdentity: old-token;info=https://old.example/cert.pem;alg=ES256\r\n\r\n")
    )

    signed = sign_request(with_identity, profile: :shaken, attest: "A", origid: origid)

    expect(signed.headers_by_key("identity").length).to eq(1)
    expect(signed.headers_by_key("identity").first.value).not_to include("old-token")
  end

  it "replaces multiple Identity headers with one" do
    raw = INVITE.sub(
      "\r\n\r\n",
      "\r\nIdentity: first;info=https://old.example/one.pem;alg=ES256" \
      "\r\nIdentity: second;info=https://old.example/two.pem;alg=ES256\r\n\r\n"
    )
    with_identities = RSIP::Message.parse(raw)

    signed = sign_request(with_identities, profile: :shaken, attest: "C", origid: origid)

    expect(signed.headers_by_key("identity").length).to eq(1)
    expect(signed.headers_by_key("identity").first.value).not_to include("first", "second")
  end

  it "raises SIPError when From is missing" do
    missing_from = RSIP::Message.parse(INVITE.sub(/^From:.*\r\n/, ""))

    expect { sign_request(missing_from) }.to raise_error(RSIP::SIPError, /missing From/i)
  end

  it "raises SIPError when To is missing" do
    missing_to = RSIP::Message.parse(INVITE.sub(/^To:.*\r\n/, ""))

    expect { sign_request(missing_to) }.to raise_error(RSIP::SIPError, /missing To/i)
  end

  it "raises SIPError for a request without a method" do
    no_method = RSIP::Message::SIPRequest.new(nil, {}, [])

    expect { sign_request(no_method) }.to raise_error(RSIP::SIPError, /no method/i)
  end

  it "signs a base PASSporT when no profile is supplied" do
    signed = sign_request
    token = token_from(signed)
    header = decode_header(token)
    payload = decode_payload(token)

    expect(header).not_to have_key("ppt")
    expect(payload).not_to have_key("attest")
    expect(payload).not_to have_key("origid")
    expect(signed.headers_by_key("identity").first.value).not_to include("ppt=")
  end

  it "uses an explicit identity override" do
    signed = sign_request(
      identity: "+14155550199",
      profile: :shaken,
      attest: "A",
      origid: origid
    )
    payload = decode_payload(token_from(signed))

    expect(payload.fetch("orig")).to eq("tn" => "+14155550199")
  end
end