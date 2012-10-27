#RSIP
A basic Ruby SIP parser and builder

## Installation
```
gem install rsip
```

## Usage
```ruby
require 'rsip'

s = <<STR
SIP/2.0 300 Redirect\r\n
To: <sip:99950246380762@routengn.com>;tag=610368589\r\n
From: "4783979336" <sip:4783979336@7.7.7.7>;tag=3546475198-453428\r\n
Call-ID: 8052373-3546475198-453386@ny75_msc1.example.net\r\n
CSeq: 1 INVITE\r\n
Via: SIP/2.0/UDP 4.4.4.4:5060;branch=z9hG4bK159566b75ce3a1f457f23fc65f07d073\r\n
Contact: <sip:50246380762@3.3.3.3;dtg=BETLUASGUAT>\r\n\r\n
STR

sip_response = RSIP::Message.parse s
```
