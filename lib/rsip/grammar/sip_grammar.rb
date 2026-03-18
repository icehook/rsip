module RSIP
  module Grammar
    # RFC 3261 Section 25 ABNF grammar rules defined as Ruby constants and Grammar::Rule instances.
    # Character class rules are derived from RFC 2234 (ABNF for Syntax Specifications) as referenced
    # by RFC 3261 Section 25.1.
    #
    # All constants in this module are direct transliterations of the ABNF productions
    # defined in RFC 3261 Section 25 and RFC 2234. They are used by {RSIP::Grammar.validate}
    # and exposed via {RSIP::Grammar.rule} for programmatic grammar checking.
    #
    # RFC 3261 Section 25: ABNF grammar for SIP.
    # RFC 2234: ABNF for Syntax Specifications.
    # RFC 3966: tel URI syntax.
    module SIPGrammar
      # --- RFC 2234 / RFC 3261 Section 25.1 Core ABNF Character Rules ---

      # ALPHA = %x41-5A / %x61-7A
      ALPHA = /[A-Za-z]/

      # DIGIT = %x30-39
      DIGIT = /[0-9]/

      # alphanum = ALPHA / DIGIT
      ALPHANUM = /[A-Za-z0-9]/

      # CRLF = CR LF = %x0D.0A
      CRLF = /\r\n/

      # SP = %x20
      SP = / /

      # HTAB = %x09
      HTAB = /\t/

      # WSP = SP / HTAB
      WSP = /[ \t]/

      # LWS = [*WSP CRLF] 1*WSP  (linear whitespace)
      LWS = /(?:[ \t]*\r\n)?[ \t]+/

      # SWS = [LWS]  (sep-whitespace, optional)
      SWS = /(?:(?:[ \t]*\r\n)?[ \t]+)?/

      # token = 1*(alphanum / "-" / "." / "!" / "%" / "*" / "_" / "+" / "`" / "'" / "~")
      # RFC 3261 Section 25.1 / RFC 2234 Section 2.3: terminal token character class.
      TOKEN_CHAR_CLASS = "A-Za-z0-9\\-\\.!%\\*_\\+`'~".freeze
      # @return [Regexp] matches one or more token characters per RFC 3261 Section 25.1
      TOKEN = /[#{TOKEN_CHAR_CLASS}]+/

      # --- RFC 3261 Section 25 SIP-Version ---
      # SIP-Version = "SIP" "/" 1*DIGIT "." 1*DIGIT
      SIP_VERSION_PATTERN = /\ASIP\/(\d+)\.(\d+)\z/

      # The canonical SIP version used in all SIP/2.0 messages.
      CANONICAL_SIP_VERSION = "SIP/2.0".freeze

      # --- RFC 3261 Section 8 / Section 25: SIP Methods ---
      # Derived from RSIP::Message::Parser::STRICT_REQUEST_METHODS to maintain a single source of truth.
      # This alias ensures grammar validation and parser strict-mode always agree on the method list.
      STRICT_REQUEST_METHODS = RSIP::Message::Parser::STRICT_REQUEST_METHODS

      # RFC 3261 defines six core methods (case-sensitive per spec).
      CORE_METHODS = %w[
        INVITE
        ACK
        BYE
        CANCEL
        REGISTER
        OPTIONS
      ].freeze

      # Methods defined in related RFCs and commonly used in practice.
      # RFC 3262 (PRACK), RFC 3265 (SUBSCRIBE/NOTIFY), RFC 3311 (UPDATE),
      # RFC 3428 (MESSAGE), RFC 3515 (REFER), RFC 3903 (PUBLISH), RFC 2976 (INFO)
      EXTENDED_METHODS = (STRICT_REQUEST_METHODS - CORE_METHODS).freeze

      # All RFC-recognized standard SIP methods (core + common extensions), core-first ordering.
      STANDARD_METHODS = (CORE_METHODS + EXTENDED_METHODS).freeze

      # Strict method pattern: matches only STANDARD_METHODS (case-sensitive).
      STRICT_METHOD_PATTERN = /\A(?:#{STANDARD_METHODS.join("|")})\z/

      # Lenient method pattern: matches any valid token (extension-method allowed).
      # extension-method = token (RFC 3261 Section 25)
      LENIENT_METHOD_PATTERN = /\A[#{TOKEN_CHAR_CLASS}]+\z/

      # --- RFC 3261 Section 7.2 / Section 25: Status-Code and Reason-Phrase ---
      # Status-Code = 3DIGIT
      STATUS_CODE_PATTERN = /\A\d{3}\z/

      # Status code class ranges per RFC 3261 Section 21.
      INFORMATIONAL_CODES = (100..199).freeze  # 1xx Provisional
      SUCCESS_CODES = (200..299).freeze        # 2xx Success
      REDIRECTION_CODES = (300..399).freeze    # 3xx Redirection
      CLIENT_ERROR_CODES = (400..499).freeze   # 4xx Request Failure
      SERVER_ERROR_CODES = (500..599).freeze   # 5xx Server Failure
      GLOBAL_FAILURE_CODES = (600..699).freeze # 6xx Global Failure

      # Valid status code range (100-699 inclusive per RFC 3261).
      VALID_STATUS_RANGE = (100..699).freeze

      # Reason-Phrase = *(reserved / unreserved / escaped / UTF8-NONASCII / UTF8-CONT / SP / HTAB)
      # Simplified: any characters except bare CR or LF.
      REASON_PHRASE_PATTERN = /\A[^\r\n]*\z/

      # --- RFC 3261 Section 7.3 / Section 25: Header Fields ---
      # field-name = token
      FIELD_NAME_PATTERN = /\A[A-Za-z0-9\-\.!%\*_\+`'~]+\z/

      # HCOLON = *( SP / HTAB ) ":" SWS
      HCOLON_PATTERN = /[ \t]*:(?:(?:[ \t]*\r\n)?[ \t]+)?/

      # message-header = field-name HCOLON field-value CRLF
      # Simplified pattern for header line validation (without trailing CRLF).
      # Disallow bare CR/LF in field-value to avoid header injection / malformed lines.
      MESSAGE_HEADER_PATTERN = /\A[A-Za-z0-9\-\.!%\*_\+`'~]+#{HCOLON_PATTERN.source}[^\r\n]*\z/

      # --- RFC 3261 Section 25 / Section 7.1: Request-Line ---
      # Request-Line = Method SP Request-URI SP SIP-Version CRLF
      # Accepts optional trailing CRLF for line-by-line validation.
      REQUEST_LINE_PATTERN = /\A[A-Za-z0-9\-\.!%\*_\+`'~]+ [^\s]+ SIP\/\d+\.\d+(?:\r\n)?\z/

      # --- RFC 3261 Section 25 / Section 7.2: Status-Line ---
      # Status-Line = SIP-Version SP Status-Code SP Reason-Phrase CRLF
      # Accepts optional trailing CRLF and optional reason phrase.
      STATUS_LINE_PATTERN = /\ASIP\/\d+\.\d+ \d{3}(?: [^\r\n]*)?(?:\r\n)?\z/

      # --- RFC 3261 Section 20: Compact Header Form Mapping ---
      # Maps single-character compact header names to their canonical standard names.
      # References: RFC 3261 Section 20, Table 1.
      COMPACT_HEADER_MAP = {
        "c" => "Content-Type",
        "e" => "Content-Encoding",
        "f" => "From",
        "i" => "Call-ID",
        "k" => "Supported",
        "l" => "Content-Length",
        "m" => "Contact",
        "s" => "Subject",
        "t" => "To",
        "v" => "Via"
      }.freeze
    end

    # Register Grammar::Rule instances for all RFC 3261 Section 25 grammar rules.
    # These are accessible via RSIP::Grammar.rule(:name) and RSIP::Grammar.validate(:name, input).

    # RFC 3261 s.25 / RFC 2234 s.6.1: SIP-Version = "SIP" "/" 1*DIGIT "." 1*DIGIT
    define_rule(
      :sip_version,
      SIPGrammar::SIP_VERSION_PATTERN,
      "SIP-Version = \"SIP\" \"/\" 1*DIGIT \".\" 1*DIGIT"
    )

    # RFC 3261 s.8 / s.25: Method (strict - SIP standard methods from STANDARD_METHODS)
    define_rule(
      :method_strict,
      SIPGrammar::STRICT_METHOD_PATTERN,
      "Method = one of INVITE, ACK, BYE, CANCEL, OPTIONS, REGISTER, REFER, SUBSCRIBE, NOTIFY, INFO, PRACK, UPDATE (strict; matches STANDARD_METHODS)"
    )

    # RFC 3261 s.8 / s.25: Method (lenient - any token, allows extension-method)
    define_rule(
      :method,
      SIPGrammar::LENIENT_METHOD_PATTERN,
      "Method = token (lenient, allows extension-method)"
    )

    # RFC 3261 s.7.2 / s.25: Status-Code = 3DIGIT
    define_rule(
      :status_code,
      SIPGrammar::STATUS_CODE_PATTERN,
      "Status-Code = 3DIGIT"
    )

    # RFC 3261 s.7.2 / s.25: Reason-Phrase
    define_rule(
      :reason_phrase,
      SIPGrammar::REASON_PHRASE_PATTERN,
      "Reason-Phrase = *(reserved / unreserved / escaped / UTF8-NONASCII / SP / HTAB)"
    )

    # RFC 3261 s.7.3 / s.25: field-name = token
    define_rule(
      :field_name,
      SIPGrammar::FIELD_NAME_PATTERN,
      "field-name = token"
    )

    # RFC 3261 s.7.3 / s.25: message-header = field-name HCOLON field-value
    define_rule(
      :message_header,
      SIPGrammar::MESSAGE_HEADER_PATTERN,
      "message-header = field-name HCOLON field-value"
    )

    # RFC 3261 s.7.1 / s.25: Request-Line = Method SP Request-URI SP SIP-Version CRLF
    define_rule(
      :request_line,
      SIPGrammar::REQUEST_LINE_PATTERN,
      "Request-Line = Method SP Request-URI SP SIP-Version CRLF"
    )

    # RFC 3261 s.7.2 / s.25: Status-Line = SIP-Version SP Status-Code SP Reason-Phrase CRLF
    define_rule(
      :status_line,
      SIPGrammar::STATUS_LINE_PATTERN,
      "Status-Line = SIP-Version SP Status-Code SP Reason-Phrase CRLF"
    )
  end
end
