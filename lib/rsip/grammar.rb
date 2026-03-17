require "rsip/grammar/token"
require "rsip/grammar/choice"
require "rsip/grammar/sequence"
require "rsip/grammar/rule"

module RSIP
  # ABNF grammar rule definition system.
  # Provides a registry and DSL for named grammar rules derived from RFC ABNF notation.
  # Used by RSIP::Grammar::SIPGrammar to register RFC 3261 Section 25 rules.
  #
  # Also provides four composable building blocks (grammar-001):
  #   RSIP::Grammar::Token    - a single literal or character-class terminal
  #   RSIP::Grammar::Choice   - alternation (the "|" operator in ABNF)
  #   RSIP::Grammar::Sequence - concatenation (implicit in ABNF)
  #   RSIP::Grammar::Rule     - a named rule that wraps any of the above
  module Grammar
    extend self

    # Represents a single named ABNF grammar rule backed by a Regexp pattern.
    class PatternRule
      attr_reader :name, :pattern, :description

      def initialize(name, pattern, description = nil)
        @name = name.to_sym
        @pattern = Regexp === pattern ? pattern : Regexp.new(pattern)
        @anchored_pattern = Regexp.new("\\A(?:#{@pattern.source})\\z", @pattern.options)
        @description = description
      end

      # Returns a MatchData object if input matches the rule pattern, nil otherwise.
      def match(input)
        @pattern.match(input.to_s)
      end

      # Returns true if the full input string matches this rule's pattern.
      def match?(input)
        @anchored_pattern.match?(input.to_s)
      end
    end

    RULES = {}

    # Defines and registers a named grammar rule backed by the given Regexp or pattern string.
    # Returns the PatternRule instance.
    def define_rule(name, pattern, description = nil)
      rule = PatternRule.new(name, pattern, description)
      RULES[name.to_sym] = rule
      rule
    end

    # Returns the PatternRule registered under name, or nil if not defined.
    def rule(name)
      RULES[name.to_sym]
    end

    # Returns true if input fully matches the rule identified by rule_name.
    # Returns false if the rule is not registered or if input does not match.
    def validate(rule_name, input)
      r = RULES[rule_name.to_sym]
      return false unless r
      r.match?(input.to_s)
    end
  end
end

require "rsip/grammar/sip_grammar"
