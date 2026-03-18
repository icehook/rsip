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
