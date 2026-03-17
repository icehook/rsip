invite = <<~STR
  INVITE sip:999#50246380762@cp108.routengn.net;otg=3;npdi=yes;rn=2123334545 SIP/2.0
  Max-Forwards: 67
  Session-Expires: 3600;refresher=uac
  Supported: timer
  To: <sip:99950246380762@cp108.routengn.net>
  From: "4783979336" <sip:4783979336@65.200.189.117>;tag=3546475198-453428
  Contact: <sip:4783979336@65.200.189.117:5060>
  Contact: <sip:1111111111@65.200.189.117:5060>
  P-Asserted-Identity:"4783979336"<sip:4783979336@199.19.94.97>
  Call-ID: 8052373-3546475198-453386@ny75_msc1.example.net
  CSeq: 1 INVITE
  Via: SIP/2.0/UDP 65.200.189.117:5060;branch=z9hG4bK159566b75ce3a1f457f23fc65f07d073,SIP/2.0/UDP 172.17.20.241:5063
  Allow-Events: refer
  Allow-Events: hold
  Allow-Events: talk
  Content-Type: application/sdp
  Content-Length: 226

  v=0
  o=NexTone-MSW 1337455045 1337455046 IN IP4 65.200.189.117
  s=sip call
  c=IN IP4 199.19.94.97
  t=0 0
  m=audio 31362 RTP/AVP 18 0 101 13
  a=ptime:20
  a=fmtp:101 0-16
  a=rtpmap:101 telephone-event/8000
  a=fmtp:18 annexb=no
STR

INVITE = invite.gsub("\n", "\r\n")

invite = <<~STR
  INVITE sip:18569529773@7.7.7.7:5060 SIP/2.0
  Record-Route: <sip:8.8.8.8;lr;ftag=as69f26c9e>
  Record-Route: <sip:1.1.1.1;lr=on;ftag=as69f26c9e>
  Via: SIP/2.0/UDP 8.8.8.8;branch=z9hG4bK8d2a.a3360f.0
  Via: SIP/2.0/UDP 1.1.1.1;branch=z9hG4bK8d2a.50305093.1
  v: SIP/2.0/UDP 2.2.2.2:5060;branch=z9hG4bK2535b85b;rport=5060
  f: "Privado" <sip:1800565656@2.2.2.2>;tag=as69f26c9e
  t: <sip:18569529773@1.1.1.1>
  m: <sip:1800565656@2.2.2.2>
  i: 063525f45e4be26121bb01b47e7a19a4@2.2.2.2
  X-Customer-ID: 30217#
  X-Customer-IP: 1.1.1.1
  CSeq: 102 INVITE
  User-Agent: Asterisk PBX
  Max-Forwards: 68
  Date: Thu, 25 Oct 2012 17:53:18 GMT
  Allow: INVITE, ACK, CANCEL, OPTIONS, BYE, REFER, SUBSCRIBE, NOTIFY
  k: replaces
  c: application/sdp
  l: 265

  v=0
  o=root 2839 2839 IN IP4 2.2.2.2
  s=session
  c=IN IP4 2.2.2.2
  t=0 0
  m=audio 16654 RTP/AVP 18 101
  a=rtpmap:18 G729/8000
  a=fmtp:18 annexb=no
  a=rtpmap:101 telephone-event/8000
  a=fmtp:101 0-16
  a=silenceSupp:off - - - -
  a=ptime:20
  a=sendrecv
STR

INVITE_WITH_COMPACT_HEADERS = invite.gsub("\n", "\r\n")

redirect = <<~STR
  SIP/2.0 300 Redirect
  To: <sip:99950246380762@cp108.routengn.net>;tag=610368589
  From: "4783979336" <sip:4783979336@65.200.189.117>;tag=3546475198-453428
  Call-ID: 8052373-3546475198-453386@ny75_msc1.example.net
  CSeq: 1 INVITE
  Via: SIP/2.0/UDP 65.200.189.117:5060;branch=z9hG4bK159566b75ce3a1f457f23fc65f07d073
  Contact:  <sip:50246380762@65.200.189.117;dtg=BETLUASGUAT>
  Server: KETEL Research SRS 1.9.65-11112116
STR

REDIRECT = redirect.gsub("\n", "\r\n")
