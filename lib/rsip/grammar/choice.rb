module RSIP
  module Grammar
    # Alternation combinator (the "|" operator in ABNF, RFC 2234 Section 3.2).
    #
    # A Choice matches an input string when *any* one of its alternatives matches.
    # Alternatives may be Token, Rule, Sequence, or nested Choice objects.
    #
    # Example (RFC 3261 Section 25 Method):
    #   Choice.new(Token.new("INVITE"), Token.new("BYE"), Token.new("ACK"))
    class Choice
      attr_reader :alternatives

      # @param alternatives [Array<#match?, #to_regexp>] one or more matchable objects
      def initialize(*alternatives)
        if alternatives.empty?
          raise RSIP::SIPParserError, "Choice requires at least one alternative"
        end
        @alternatives = alternatives
      end

      # Returns true when any alternative fully matches +input+.
      def match?(input)
        @alternatives.any? { |a| a.match?(input) }
      end

      # Returns a non-capturing alternation Regexp built from all alternatives.
      def to_regexp
        regexps = @alternatives.map { |a| a.to_regexp }
        base_options = regexps.first ? regexps.first.options : 0

        regexps.each do |regexp|
          next if regexp.options == base_options
          raise RSIP::SIPParserError, "Inconsistent regexp options in Choice alternatives"
        end

        combined = regexps.map(&:source).join("|")
        Regexp.new("(?:#{combined})", base_options)
      end
    end
  end
end
