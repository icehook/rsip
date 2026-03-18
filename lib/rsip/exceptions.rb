module RSIP
  # Base error class for all SIP-related runtime errors.
  # Raise this for general domain-level failures (bad message type, invalid state).
  class SIPError < StandardError; end

  # Raised when a raw SIP message string cannot be parsed.
  # Subclass of {SIPError}.
  class SIPParserError < SIPError; end

  # Raised when a parsed SIP message violates RFC 3261 ABNF grammar rules.
  # Only raised in strict mode (`:strict => true`).
  # Subclass of {SIPParserError}.
  class RFCABNFError < SIPParserError; end
end
