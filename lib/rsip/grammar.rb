require "rsip/grammar/token"
require "rsip/grammar/rule"
require "rsip/grammar/choice"
require "rsip/grammar/sequence"

module RSIP
  # Grammar provides a modular ABNF token and rule definition system for
  # runtime validation of SIP messages against RFC 3261 Section 25 grammar
  # rules (RFC 2234 ABNF notation).
  #
  # The four core building blocks are:
  #   Token    - atomic terminal value (literal string or character class)
  #   Rule     - named composition of any grammar element
  #   Choice   - alternation combinator  (RFC 2234 "/")
  #   Sequence - concatenation combinator (RFC 2234 implicit concatenation)
  #
  # Example:
  #   alpha  = RSIP::Grammar::Token.new(/[A-Za-z]/)
  #   digit  = RSIP::Grammar::Token.new(/[0-9]/)
  #   alnum  = RSIP::Grammar::Rule.new("alphanum", RSIP::Grammar::Choice.new(alpha, digit))
  #   alnum.match?("A")   # => true
  #   alnum.match?("1")   # => true
  #   alnum.match?("!")   # => false
  module Grammar
  end
end
