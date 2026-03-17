require "rsip/grammar/token"
require "rsip/grammar/choice"
require "rsip/grammar/sequence"
require "rsip/grammar/rule"

module RSIP
  # Modular ABNF token/rule definition system for RFC 3261 Section 25 grammar.
  #
  # Provides four building blocks:
  #   RSIP::Grammar::Token    - a single literal or character-class terminal
  #   RSIP::Grammar::Choice   - alternation (the "|" operator in ABNF)
  #   RSIP::Grammar::Sequence - concatenation (implicit in ABNF)
  #   RSIP::Grammar::Rule     - a named rule that wraps any of the above
  module Grammar
  end
end
