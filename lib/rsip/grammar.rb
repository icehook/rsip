module RSIP
  # ABNF grammar rule definition system.
  # Provides a registry and DSL for named grammar rules derived from RFC ABNF notation.
  # Used by RSIP::Grammar::SIPGrammar to register RFC 3261 Section 25 rules.
  #
  # This module also loads the grammar-001 combinator primitives (Token, Choice,
  # Sequence, Rule) which can be used to compose structured ABNF parsers.
  module Grammar
    extend self

    # Represents a single named ABNF validation rule backed by a Regexp pattern.
    # PatternRule always performs full-string matching: regardless of whether the
    # caller supplies \A/\z anchors, the pattern is wrapped so that match? and
    # match only succeed when the entire input matches the rule.
    class PatternRule
      attr_reader :name, :pattern, :description

      def initialize(name, pattern, description = nil)
        @name = name.to_sym
        raw = pattern.is_a?(Regexp) ? pattern : Regexp.new(pattern)
        # Enforce full-string anchoring so both match and match? always validate
        # the complete input, regardless of whether the caller supplied \A/\z.
        @pattern = Regexp.new("\\A(?:#{raw.source})\\z", raw.options)
        @description = description
      end

      # Returns a MatchData object if the full input matches this rule's pattern.
      def match(input)
        @pattern.match(input.to_s)
      end

      # Returns true if the full input string matches this rule's pattern.
      def match?(input)
        @pattern.match?(input.to_s)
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

require "rsip/grammar/token"
require "rsip/grammar/choice"
require "rsip/grammar/sequence"
require "rsip/grammar/rule"
require "rsip/grammar/sip_grammar"
