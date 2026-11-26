# SIP

SIP (Session Initiation Protocol, RFC 3261) is the message protocol this gem parses and builds for carrier-grade telecom routing. The terms below name the core domain objects the gem models.

## Messages

**SIP Request**: A SIP method invocation composed of a method, a request URI, a set of headers, and an optional body.
_Avoid_: request, message

**SIP Response**: A reply to a SIP request, composed of a status code, a set of headers, and an optional body.
_Avoid_: reply, response

**Message**: A parsed SIP message, either a request or a response.
_Avoid_: packet, wire string

## Request and response elements

**Method**: The SIP verb that classifies a request (INVITE, ACK, BYE, REGISTER, OPTIONS, CANCEL, SUBSCRIBE, NOTIFY).
_Avoid_: command, operation, action

**Request URI**: The URI naming the immediate destination of a SIP request.
_Avoid_: destination, target

**Status code**: The three-digit outcome of a SIP response (100–699), whose first digit names its response class.
_Avoid_: result, error code

**Body**: The payload of a SIP message following the header/body boundary, carrying a MIME type (default `application/sdp`).
_Avoid_: payload, content

## Addresses

**SIP URI**: A `sip:` or `sips:` URI addressing a SIP user or host.
_Avoid_: address, endpoint

**TEL URI**: A `tel:` URI addressing a telephone number, either a global (E.164, `+`-prefixed) or a local number.
_Avoid_: phone number, number

## Identity and routing

**Call-ID**: A token identifying a SIP signaling exchange, shared across the dialogs and requests that belong to it.
_Avoid_: session id, call id

**Dialog**: A persistent peer-to-peer SIP relationship between two user agents, identified by a Call-ID plus local and remote tags.
_Avoid_: conversation, session

**Tag**: A token that disambiguates one dialog peer within a Call-ID.
_Avoid_: identifier

**Via**: The ordered routing path a SIP request traverses, keyed by a branch parameter.
_Avoid_: route, path

**CSeq**: The command sequence that orders requests within a dialog: a method paired with a counter.
_Avoid_: sequence, counter

**From**: The originating party of a SIP request — an address of record with an optional tag.
_Avoid_: sender, origin

**To**: The terminating party of a SIP request — an address of record with an optional tag.
_Avoid_: recipient, destination

**Contact**: The address at which a party can be reached for in-dialog requests.
_Avoid_: location

## State and headers

**Transaction**: The exchange of a SIP request with the responses it generates between two entities.
_Avoid_: call, invocation

**Header**: A named SIP field consisting of a field name and a value.
_Avoid_: field, attribute
