module RSIP
  # ABNF grammar rule definition system.
  # Provides a registry and DSL for named grammar rules derived from RFC ABNF notation.
  # Used by {RSIP::Grammar::SIPGrammar} to register RFC 3261 Section 25 rules.
  #
  # This module also loads the grammar combinator primitives (Token, Choice,
  # Sequence, Rule) which can be used to compose structured ABNF parsers.
  #
  # RFC 3261 Section 25: SIP ABNF grammar.
  # RFC 2234: ABNF for Syntax Specifications (defines the ABNF meta-language used by RFC 3261).
  module Grammar
    extend self

    # Represents a single named ABNF validation rule backed by a Regexp pattern.
    # PatternRule always performs full-string matching: regardless of whether the
    # caller supplies \A/\z anchors, the pattern is wrapped so that match? and
    # match only succeed when the entire input matches the rule.
    #
    # RFC 2234 Section 4: ABNF rules define grammar for a complete value,
    # so full-string matching is the correct semantic.
    class PatternRule
      # @return [Symbol] rule name
      # @return [Regexp] full-string-anchored pattern
      # @return [String, nil] human-readable description (e.g., the ABNF production string)
      attr_reader :name, :pattern, :description

      # @param name [String, Symbol] rule name (e.g., :sip_version)
      # @param pattern [Regexp, String] ABNF rule pattern; wrapped with \A...\z anchors
      # @param description [String, nil] optional human-readable ABNF production string
      def initialize(name, pattern, description = nil)
        @name = name.to_sym
        raw = pattern.is_a?(Regexp) ? pattern : Regexp.new(pattern)
        # Enforce full-string anchoring so both match and match? always validate
        # the complete input, regardless of whether the caller supplied \A/\z.
        @pattern = Regexp.new("\\A(?:#{raw.source})\\z", raw.options)
        @description = description
      end

      # Returns a MatchData object if the full input matches this rule's pattern.
      # RFC 2234: rules define valid complete values; partial matches are not accepted.
      #
      # @param input [String] input to match against
      # @return [MatchData, nil]
      def match(input)
        @pattern.match(input.to_s)
      end

      # Returns true if the full input string matches this rule's pattern.
      # RFC 2234: rules define valid complete values; partial matches are not accepted.
      #
      # @param input [String] input to validate
      # @return [Boolean]
      def match?(input)
        @pattern.match?(input.to_s)
      end
    end

    # Registry of all defined grammar rules, keyed by Symbol name.
    # Populated by {.define_rule} calls in {RSIP::Grammar::SIPGrammar}.
    # @return [Hash{Symbol => PatternRule}]
    RULES = {}

    # Defines and registers a named grammar rule backed by the given Regexp or pattern string.
    # RFC 2234 Section 4: each ABNF rule has a unique name.
    # Returns the {PatternRule} instance.
    #
    # @param name [String, Symbol] rule name (e.g., :sip_version, :method)
    # @param pattern [Regexp, String] pattern for this rule
    # @param description [String, nil] optional ABNF production description
    # @return [PatternRule] the registered rule
    def define_rule(name, pattern, description = nil)
      rule = PatternRule.new(name, pattern, description)
      RULES[name.to_sym] = rule
      rule
    end

    # Returns the {PatternRule} registered under name, or nil if not defined.
    #
    # @param name [String, Symbol] rule name to look up
    # @return [PatternRule, nil]
    def rule(name)
      RULES[name.to_sym]
    end

    # Returns true if input fully matches the rule identified by rule_name.
    # Returns false if the rule is not registered or if input does not match.
    # RFC 2234: full-string matching semantics for all ABNF rules.
    #
    # @param rule_name [String, Symbol] name of the rule to validate against
    # @param input [String] value to validate
    # @return [Boolean]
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
