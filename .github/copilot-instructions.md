# Copilot Instructions for rsip

## Project Overview

`rsip` is a Ruby gem that provides a basic SIP (Session Initiation Protocol) message parser and builder. It is not intended to be fully RFC-compliant but offers a simple, practical interface for parsing and constructing SIP requests and responses.

## Tech Stack

- **Language**: Ruby
- **Gem version**: defined in `lib/rsip/version.rb`
- **Testing**: RSpec (~> 2.13.0), located in `spec/`
- **Key runtime dependencies**:
  - `activesupport` (~> 4.0.0) — used for `with_indifferent_access`, `blank?`, and other core extensions
  - `hashie` (>= 2.1.1)
  - `multi_json` (>= 1.1)
  - `i18n` (~> 0.6.1)
  - `pry` (>= 0.9.12.0)

## Repository Structure

```
lib/
  rsip.rb                          # Main entry point
  rsip/
    version.rb                     # Gem version constant
    exceptions.rb                  # Custom exception classes
    tree.rb                        # Response code lookup
    message.rb                     # Message.parse entry point
    message/
      parser.rb                    # Parses request/response start lines
      sip_request.rb               # SIPRequest model
      sip_response.rb              # SIPResponse model
      sip_uri.rb                   # SIP URI handling
      headers/
        header.rb                  # Header base class and parser
        generic_header.rb          # Generic (unrecognized) header
        parsed_value.rb            # Typed header value parsing
spec/
  spec_helper.rb                   # RSpec configuration and shared fixtures
  support/                         # Shared test fixtures and helpers
  lib/
    rsip/                          # Unit specs mirroring lib/ layout
```

## Coding Conventions

- Use **double quotes** for Ruby strings.
- Use **two spaces** for indentation (no tabs).
- Namespace all code under the `RSIP` module.
- SIP header keys are treated case-insensitively using `with_indifferent_access` from ActiveSupport.
- Follow the existing module/class structure when adding new header types or features.
- Keep parsing logic in `lib/rsip/message/parser.rb` and model behaviour on `SIPRequest` / `SIPResponse`.

## Running Tests

```bash
bundle install
bundle exec rspec
```

Test files live in `spec/lib/rsip/` and mirror the structure of `lib/rsip/`. Use RSpec's `describe` / `it` blocks consistent with the existing specs. Shared fixture strings (e.g. `REDIRECT`, `INVITE_WITH_COMPACT_HEADERS`) are defined in `spec/support/`.

## Building and Installing

```bash
gem build rsip.gemspec
gem install rsip-<version>.gem
```

## Key Concepts

- **`RSIP::Message.parse(data)`** — top-level entry point; returns a `SIPRequest` or `SIPResponse`.
- **`SIPResponse.build(version, status, headers)`** — builds a serialized SIP response from parts.
- **`Header.parse_line(line, opts)`** — parses a single SIP header line into a `Header` object.
- Headers support both full names (e.g. `"Content-Type"`) and compact forms (e.g. `"c"`).
- Call `init_headers_map` on a parsed message before using `headers_by_key`.
