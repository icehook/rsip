module RSIP
  module Grammar
    # Represents an ABNF alternation combinator (the "/" operator).
    # Tries each alternative in order and returns the result for the first
    # one that matches, analogous to ordered choice in PEG grammars.
    # Supports arbitrary nesting of {Token}, {Rule}, {Sequence}, and other {Choice} elements.
    #
    # RFC 2234 Section 3.2: "Rule1 / Rule2" -- alternatives are tested left to right.
    # RFC 2234 Section 3.2: "The first alternative that produces a match is used."
    class Choice
      # @return [Array<Token, Rule, Sequence, Choice>] ordered list of alternative grammar elements
      attr_reader :alternatives

      # @param alternatives [Array<#consume>] one or more grammar elements to try in order
      # @raise [ArgumentError] if no alternatives given or any element does not respond to consume
      def initialize(*alternatives)
        raise ArgumentError, "Choice requires at least one alternative" if alternatives.empty?

        alternatives.each do |alt|
          unless alt.respond_to?(:consume)
            raise ArgumentError, "Each alternative must respond to consume"
          end
        end

        @alternatives = alternatives
      end

      # Returns [matched_string, remaining_string] for the first matching
      # alternative, or nil when no alternative matches.
      # RFC 2234 Section 3.2: ordered choice; first match wins.
      #
      # @param input [String, nil] input string to consume from
      # @return [Array<String>, nil] two-element array [matched, remaining], or nil
      def consume(input)
        @alternatives.each do |alt|
          result = alt.consume(input)
          return result if result
        end

        nil
      end

      # Returns true when at least one alternative matches +input+.
      # @param input [String, nil] input string
      # @return [Boolean]
      def match?(input)
        !consume(input).nil?
      end
    end
  end
end
