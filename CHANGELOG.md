# Overview

## Unreleased

### Added

* `bin/console` -- interactive Pry-based REPL (falls back to IRB) with pre-parsed sample messages (`invite`, `compact`, `redirect`), raw SIP string constants, and console helpers (`parse`, `sip_pp`, `resolve`, `response_codes`, `help`); start with `bundle exec bin/console`
* `SIPRequest#parsed_body` -- returns an `RSIP::Message::Body` wrapping the raw body with MIME type interpretation; defaults to `application/sdp` for INVITE requests without a `Content-Type` header (RFC 3261 Section 7.4.1); returns `nil` when the body is empty
* `RSIP::Dialog` -- RFC 3261 Section 12 dialog state machine with `from_uac` / `from_uas` factory methods, `confirm!` / `terminate!` state transitions, `validate_in_dialog_request`, `route_request`, and `early?` / `confirmed?` / `terminated?` predicates
* `RSIP::Dialog` attributes: `local_cseq`, `remote_cseq`, `remote_target` tracking dialog CSeq state and remote contact URI

### Changed

* `RSIP::Dialog::DIALOG_STATES` renamed to `RSIP::Dialog::STATES`

## 0.2.9

### Changes

* improved Ruby 3.4 compatibility by replacing deprecated URI APIs (`URI.unescape`, `URI.encode`) with supported equivalents
* added `cgi` require and adjusted URI encoding/decoding paths in parser and SIP URI helpers
* updated gem requirements for improved compatibility (`rspec ~> 3.0`, loosened `activesupport` and `i18n` runtime constraints)

## 0.2.8

### Changes

* changed gem requirements for activesupport and i18n
* refactored internal `RSIP::Message.parse` into private helper methods (`_extract_heading`, `_collect_headers`, `_instantiate_message`) for maintainability; no public API or behavioral change

## 0.2.7

### Changes

* changed multi_json version reqs

## 0.2.6

### Changes

* fixed status_code bug

## 0.2.4

### Changes

* moved regexps into constants
* removed a ';' from the AOR regexp to handle URIs that aren't enclosed in '<>'

## 0.2.2

### Changes

* small performance updates
* hashie updated to 2.0.5
