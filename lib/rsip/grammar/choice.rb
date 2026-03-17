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

      # Attempts to consume a prefix of +input+ that matches any alternative.
      # Returns [matched_string, remaining_string] on success, or nil on failure.
      # Tries each alternative individually to preserve per-alternative regexp options.
      def consume(input)
        return nil if input.nil?

        str = input.to_s
        @alternatives.each do |alt|
          re = Regexp.new("\\A(?:#{alt.to_regexp.source})", alt.to_regexp.options)
          m = re.match(str)
          return [m[0], str[m[0].length..]] if m
        end

        nil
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
