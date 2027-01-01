require "spec_helper"

include RSIP::Message

# SDP body used across tests (CRLF line endings per RFC 4566)
SDP_BODY = [
  "v=0",
  "o=NexTone-MSW 1337455045 1337455046 IN IP4 65.200.189.117",
  "s=sip call",
  "c=IN IP4 199.19.94.97",
  "t=0 0",
  "m=audio 31362 RTP/AVP 18 0 101 13",
  "a=ptime:20",
  "a=fmtp:101 0-16",
  "a=rtpmap:101 telephone-event/8000",
  "a=fmtp:18 annexb=no"
].join("\r\n")

SDP_BODY_MULTI = [
  "v=0",
  "o=root 2839 2839 IN IP4 2.2.2.2",
  "s=session",
  "c=IN IP4 2.2.2.2",
  "t=0 0",
  "m=audio 16654 RTP/AVP 18 101",
  "a=rtpmap:18 G729/8000",
  "m=video 16000 RTP/AVP 96 97",
  "a=rtpmap:96 H264/90000"
].join("\r\n")

describe RSIP::SDP do
  describe "#media_lines" do
    it "returns all m= lines from the SDP body" do
      sdp = RSIP::SDP.new(SDP_BODY)
      sdp.media_lines.should == ["m=audio 31362 RTP/AVP 18 0 101 13"]
    end

    it "returns multiple m= lines when present" do
      sdp = RSIP::SDP.new(SDP_BODY_MULTI)
      sdp.media_lines.length.should == 2
    end

    it "returns an empty array when no media lines are present" do
      sdp = RSIP::SDP.new("v=0\r\no=test 1 2 IN IP4 1.2.3.4\r\n")
      sdp.media_lines.should == []
    end
  end

  describe "#media_types" do
    it "returns unique media type strings" do
      sdp = RSIP::SDP.new(SDP_BODY)
      sdp.media_types.should == ["audio"]
    end

    it "returns multiple media types" do
      sdp = RSIP::SDP.new(SDP_BODY_MULTI)
      sdp.media_types.should include("audio")
      sdp.media_types.should include("video")
    end

    it "returns an empty array when no media lines are present" do
      sdp = RSIP::SDP.new("v=0\r\n")
      sdp.media_types.should == []
    end
  end

  describe "#codecs_for_media" do
    it "returns codec payload type integers for audio" do
      sdp = RSIP::SDP.new(SDP_BODY)
      sdp.codecs_for_media("audio").should == [18, 0, 101, 13]
    end

    it "returns codec payload types only for the requested media type" do
      sdp = RSIP::SDP.new(SDP_BODY_MULTI)
      sdp.codecs_for_media("video").should == [96, 97]
    end

    it "returns an empty array for an unknown media type" do
      sdp = RSIP::SDP.new(SDP_BODY)
      sdp.codecs_for_media("video").should == []
    end
  end

  describe "#extract_codecs" do
    it "returns all codec payload type integers across all media lines" do
      sdp = RSIP::SDP.new(SDP_BODY)
      sdp.extract_codecs.should == [18, 0, 101, 13]
    end

    it "returns codecs from multiple media lines" do
      sdp = RSIP::SDP.new(SDP_BODY_MULTI)
      sdp.extract_codecs.should include(18)
      sdp.extract_codecs.should include(101)
      sdp.extract_codecs.should include(96)
      sdp.extract_codecs.should include(97)
    end

    it "returns an empty array when no media lines are present" do
      sdp = RSIP::SDP.new("v=0\r\n")
      sdp.extract_codecs.should == []
    end
  end

  describe "#connection_info" do
    it "returns the connection address from the c= line" do
      sdp = RSIP::SDP.new(SDP_BODY)
      sdp.connection_info.should == "199.19.94.97"
    end

    it "returns nil when no c= line is present" do
      sdp = RSIP::SDP.new("v=0\r\nm=audio 5000 RTP/AVP 0\r\n")
      sdp.connection_info.should be_nil
    end
  end

  describe "line ending tolerance" do
    it "parses SDP with bare LF line endings" do
      body = "v=0\no=test 1 2 IN IP4 1.2.3.4\nc=IN IP4 1.2.3.4\nm=audio 5000 RTP/AVP 0 8\n"
      sdp = RSIP::SDP.new(body)
      sdp.connection_info.should == "1.2.3.4"
      sdp.codecs_for_media("audio").should == [0, 8]
    end
  end

  describe "integration with SIPRequest#sdp" do
    it "returns an RSIP::SDP instance for a parsed INVITE with SDP body" do
      req = Message.parse(INVITE)
      req.sdp.should be_an_instance_of(RSIP::SDP)
    end

    it "returns correct media types from parsed INVITE body" do
      req = Message.parse(INVITE)
      req.sdp.media_types.should == ["audio"]
    end

    it "returns correct codecs from parsed INVITE body" do
      req = Message.parse(INVITE)
      req.sdp.codecs_for_media("audio").should == [18, 0, 101, 13]
    end

    it "returns correct connection info from parsed INVITE body" do
      req = Message.parse(INVITE)
      req.sdp.connection_info.should == "199.19.94.97"
    end

    it "returns nil when the request has no body" do
      msg = "INVITE sip:user@example.com SIP/2.0\r\nTo: <sip:user@example.com>\r\n\r\n"
      req = Message.parse(msg)
      req.sdp.should be_nil
    end
  end
end

# =============================================================================
# RFC 8866 — direction attributes and media section parsing
# =============================================================================
describe RSIP::SDP, "RFC 8122 certificate fingerprint" do
  let(:sdp_with_media_fingerprint) do
    [
      "v=0",
      "o=- 1 1 IN IP4 192.0.2.1",
      "s=-",
      "c=IN IP4 192.0.2.1",
      "t=0 0",
      "m=audio 20000 RTP/SAVPF 0 8",
      "a=rtcp-mux",
      "a=fingerprint:SHA-256 12:34:56:78:9A:BC:DE:F0:12:34:56:78:9A:BC:DE:F0",
      "a=setup:actpass"
    ].join("\r\n")
  end

  it "parses the hash function and hex octets" do
    RSIP::SDP.new(sdp_with_media_fingerprint).fingerprints.should == [
      { :hash_func => "SHA-256", :fingerprint => "12:34:56:78:9A:BC:DE:F0:12:34:56:78:9A:BC:DE:F0" }
    ]
  end

  it "reports fingerprint presence" do
    RSIP::SDP.new(sdp_with_media_fingerprint).fingerprint?.should == true
    RSIP::SDP.new("v=0\r\nm=audio 20000 RTP/AVP 0").fingerprint?.should == false
  end

  it "does not treat a bare a=fingerprint attribute as a fingerprint" do
    RSIP::SDP.new("v=0\r\na=fingerprint\r\nm=audio 20000 RTP/AVP 0").fingerprints.should == []
  end
end

describe RSIP::SDP, "RFC 8866 direction and media sections" do
  let(:sdp_sendrecv) do
    [
      "v=0",
      "o=- 1 1 IN IP4 192.0.2.1",
      "s=-",
      "c=IN IP4 192.0.2.1",
      "t=0 0",
      "m=audio 20000 RTP/AVP 0 8 101",
      "a=rtpmap:0 PCMU/8000",
      "a=rtpmap:8 PCMA/8000",
      "a=rtpmap:101 telephone-event/8000",
      "a=sendrecv"
    ].join("\r\n")
  end

  let(:sdp_sendonly) do
    [
      "v=0",
      "o=- 1 1 IN IP4 192.0.2.1",
      "s=-",
      "c=IN IP4 192.0.2.1",
      "t=0 0",
      "a=sendonly",
      "m=audio 20000 RTP/AVP 0 8",
      "a=rtpmap:0 PCMU/8000"
    ].join("\r\n")
  end

  let(:sdp_audio_video) do
    [
      "v=0",
      "o=- 2 2 IN IP4 10.0.0.1",
      "s=-",
      "c=IN IP4 10.0.0.1",
      "t=0 0",
      "m=audio 30000 RTP/AVP 0 8",
      "a=sendrecv",
      "m=video 30002 RTP/AVP 96",
      "a=rtpmap:96 H264/90000",
      "a=recvonly"
    ].join("\r\n")
  end

  describe "#direction" do
    it "returns sendrecv as default when no session-level direction attribute" do
      sdp = RSIP::SDP.new(sdp_sendrecv)
      # no session-level attribute here — direction is on media level
      expect(sdp.direction).to eq("sendrecv")
    end

    it "returns the session-level direction attribute when present" do
      sdp = RSIP::SDP.new(sdp_sendonly)
      expect(sdp.direction).to eq("sendonly")
    end
  end

  describe "#direction_for_media" do
    it "returns media-level direction when present" do
      sdp = RSIP::SDP.new(sdp_sendrecv)
      expect(sdp.direction_for_media(0)).to eq("sendrecv")
    end

    it "falls back to session-level direction when media has none" do
      sdp = RSIP::SDP.new(sdp_sendonly)
      expect(sdp.direction_for_media(0)).to eq("sendonly")
    end

    it "returns per-media direction independently for each section" do
      sdp = RSIP::SDP.new(sdp_audio_video)
      expect(sdp.direction_for_media(0)).to eq("sendrecv")
      expect(sdp.direction_for_media(1)).to eq("recvonly")
    end

    it "returns nil for out-of-range index" do
      sdp = RSIP::SDP.new(sdp_sendrecv)
      expect(sdp.direction_for_media(99)).to be_nil
    end
  end

  describe "#media_sections" do
    it "returns one section per m= line" do
      sdp = RSIP::SDP.new(sdp_audio_video)
      expect(sdp.media_sections.length).to eq(2)
    end

    it "parses type, port, proto, and formats" do
      sdp = RSIP::SDP.new(sdp_sendrecv)
      section = sdp.media_sections.first
      expect(section[:type]).to eq("audio")
      expect(section[:port]).to eq(20000)
      expect(section[:proto]).to eq("RTP/AVP")
      expect(section[:formats]).to eq([0, 8, 101])
    end

    it "collects a= attributes per section" do
      sdp = RSIP::SDP.new(sdp_sendrecv)
      attrs = sdp.media_sections.first[:attributes]
      expect(attrs).to include("sendrecv")
      expect(attrs.any? { |a| a.start_with?("rtpmap:0") }).to be true
    end
  end

  describe "#rejected_media?" do
    let(:sdp_with_rejected) do
      [
        "v=0",
        "o=- 1 1 IN IP4 1.2.3.4",
        "s=-",
        "c=IN IP4 1.2.3.4",
        "t=0 0",
        "m=audio 20000 RTP/AVP 0",
        "m=video 0 RTP/AVP 96"
      ].join("\r\n")
    end

    it "returns false for active stream" do
      sdp = RSIP::SDP.new(sdp_with_rejected)
      expect(sdp.rejected_media?(0)).to be false
    end

    it "returns true for port-0 stream (RFC 3264 rejection)" do
      sdp = RSIP::SDP.new(sdp_with_rejected)
      expect(sdp.rejected_media?(1)).to be true
    end
  end

  describe "#rtpmap_for_media" do
    it "parses rtpmap attributes for a media section" do
      sdp = RSIP::SDP.new(sdp_sendrecv)
      maps = sdp.rtpmap_for_media(0)
      expect(maps.length).to eq(3)
      pcmu = maps.find { |m| m[:payload_type] == 0 }
      expect(pcmu[:encoding]).to eq("PCMU")
      expect(pcmu[:clock_rate]).to eq(8000)
    end

    it "returns empty array for out-of-range index" do
      sdp = RSIP::SDP.new(sdp_sendrecv)
      expect(sdp.rtpmap_for_media(99)).to eq([])
    end

    it "parses channel count when present" do
      body = "v=0\r\no=- 1 1 IN IP4 1.2.3.4\r\ns=-\r\nt=0 0\r\n" \
             "m=audio 20000 RTP/AVP 9\r\na=rtpmap:9 G722/8000/2\r\n"
      sdp  = RSIP::SDP.new(body)
      maps = sdp.rtpmap_for_media(0)
      expect(maps.first[:channels]).to eq(2)
    end
  end
end

# =============================================================================
# RFC 3264 — Offer/Answer model
# =============================================================================
describe RSIP::SDP::OfferAnswer, "RFC 3264 offer/answer" do
  let(:offer_body) do
    [
      "v=0",
      "o=- 1 1 IN IP4 192.0.2.1",
      "s=-",
      "c=IN IP4 192.0.2.1",
      "t=0 0",
      "m=audio 20000 RTP/AVP 0 8 18 101",
      "a=rtpmap:0 PCMU/8000",
      "a=rtpmap:8 PCMA/8000",
      "a=rtpmap:18 G729/8000",
      "a=rtpmap:101 telephone-event/8000",
      "a=sendrecv"
    ].join("\r\n")
  end

  let(:offer_with_video) do
    [
      "v=0",
      "o=- 1 1 IN IP4 10.0.0.1",
      "s=-",
      "c=IN IP4 10.0.0.1",
      "t=0 0",
      "m=audio 20000 RTP/AVP 0 8",
      "a=rtpmap:0 PCMU/8000",
      "a=rtpmap:8 PCMA/8000",
      "a=sendrecv",
      "m=video 20002 RTP/AVP 96",
      "a=rtpmap:96 H264/90000",
      "a=sendrecv"
    ].join("\r\n")
  end

  let(:offer_sendonly) do
    [
      "v=0",
      "o=- 1 1 IN IP4 192.0.2.1",
      "s=-",
      "c=IN IP4 192.0.2.1",
      "t=0 0",
      "m=audio 20000 RTP/AVP 0 8",
      "a=rtpmap:0 PCMU/8000",
      "a=sendonly"
    ].join("\r\n")
  end

  subject(:answer_sdp_str) do
    RSIP::SDP::OfferAnswer.answer(
      RSIP::SDP.new(offer_body),
      supported_codecs: [0, 8, 101],
      local_host: "203.0.113.5",
      local_audio_port: 30000,
      session_id: "12345"
    )
  end

  it "produces a valid SDP string starting with v=0" do
    expect(answer_sdp_str).to start_with("v=0\r\n")
  end

  it "includes the local host in the c= line" do
    expect(answer_sdp_str).to include("c=IN IP4 203.0.113.5")
  end

  it "includes the local audio port" do
    expect(answer_sdp_str).to include("m=audio 30000")
  end

  it "limits codecs to the intersection of offer and supported codecs" do
    # offer has 0,8,18,101; supported is 0,8,101 => should have 0,8,101 (not 18)
    m_line = answer_sdp_str.lines.find { |l| l.start_with?("m=audio") }
    formats = m_line.chomp.split(" ")[3..-1].map(&:to_i)
    expect(formats).to match_array([0, 8, 101])
    expect(formats).not_to include(18)
  end

  it "includes rtpmap lines for accepted codecs" do
    expect(answer_sdp_str).to include("a=rtpmap:0 PCMU/8000")
    expect(answer_sdp_str).to include("a=rtpmap:8 PCMA/8000")
    expect(answer_sdp_str).to include("a=rtpmap:101 telephone-event/8000")
    expect(answer_sdp_str).not_to include("a=rtpmap:18")
  end

  it "does not include explicit sendrecv (RFC 3264 default)" do
    expect(answer_sdp_str).not_to include("a=sendrecv")
  end

  context "when offer is sendonly" do
    subject(:answer_str) do
      RSIP::SDP::OfferAnswer.answer(
        RSIP::SDP.new(offer_sendonly),
        supported_codecs: [0, 8],
        local_host: "203.0.113.5",
        session_id: "99"
      )
    end

    it "inverts sendonly to recvonly in the answer (RFC 3264 Section 6.1)" do
      expect(answer_str).to include("a=recvonly")
    end
  end

  context "when the offer is inactive" do
    let(:offer_body) { "#{offer_sendonly.sub("a=sendonly", "a=inactive")}\r\n" }

    it "answers with inactive media" do
      expect(RSIP::SDP.new(answer_sdp_str).direction_for_media(0)).to eq("inactive")
    end

    it "does not reactivate the stream with a direction override" do
      answer = described_class.answer(
        RSIP::SDP.new(offer_body), supported_codecs: [0, 8],
        local_host: "203.0.113.5", direction: "sendrecv"
      )
      expect(RSIP::SDP.new(answer).direction_for_media(0)).to eq("inactive")
    end
  end

  context "when the offer already rejects a supported audio stream" do
    let(:offer_body) do
      "#{offer_sendonly.sub("m=audio 20000", "m=audio 0")}\r\nm=audio 20002 RTP/AVP 0\r\n"
    end

    it "keeps the first port at zero and uses the local port for the next stream" do
      sections = RSIP::SDP.new(answer_sdp_str).media_sections
      expect(sections.map { |section| section[:port] }).to eq([0, 30000])
    end
  end

  context "when offer has video that the answerer does not support" do
    subject(:answer_str) do
      RSIP::SDP::OfferAnswer.answer(
        RSIP::SDP.new(offer_with_video),
        supported_codecs: [0, 8], # no video codec 96
        local_host: "203.0.113.5",
        session_id: "77"
      )
    end

    it "rejects the video stream with port 0 (RFC 3264 Section 8.2)" do
      m_video = answer_str.lines.find { |l| l.start_with?("m=video") }
      expect(m_video).not_to be_nil
      port = m_video.split(" ")[1].to_i
      expect(port).to eq(0)
    end

    it "still accepts the audio stream" do
      m_audio = answer_str.lines.find { |l| l.start_with?("m=audio") }
      expect(m_audio).not_to be_nil
      expect(m_audio.split(" ")[1].to_i).to be > 0
    end
  end

  context "when the caller overrides the direction" do
    subject(:answer_str) do
      RSIP::SDP::OfferAnswer.answer(
        RSIP::SDP.new(offer_body),
        supported_codecs: [0, 8],
        local_host: "203.0.113.5",
        session_id: "55",
        direction: "inactive"
      )
    end

    it "uses the overridden direction" do
      expect(answer_str).to include("a=inactive")
    end
  end

  context "when offer has no codec overlap" do
    let(:offer_no_overlap) do
      [
        "v=0",
        "o=- 1 1 IN IP4 1.2.3.4",
        "s=-",
        "c=IN IP4 1.2.3.4",
        "t=0 0",
        "m=audio 20000 RTP/AVP 9 18"
      ].join("\r\n")
    end

    it "rejects the stream with port 0" do
      answer = RSIP::SDP::OfferAnswer.answer(
        RSIP::SDP.new(offer_no_overlap),
        supported_codecs: [0, 8],
        local_host: "1.2.3.5",
        session_id: "11"
      )
      m_line = answer.lines.find { |l| l.start_with?("m=audio") }
      expect(m_line.split(" ")[1].to_i).to eq(0)
    end
  end
end
