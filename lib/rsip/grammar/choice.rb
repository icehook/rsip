module RSIP
  module Grammar
    # Represents an ABNF alternation combinator (the "/" operator).
    # Tries each alternative in order and returns the result for the first
    # one that matches, analogous to ordered choice in PEG grammars.
    # Supports arbitrary nesting of Token, Rule, Sequence, and other Choice elements.
    #
    # RFC 2234 s.3.2: "Rule1 / Rule2" -- alternatives are tested left to right.
    class Choice
      attr_reader :alternatives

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
      def consume(input)
        @alternatives.each do |alt|
          result = alt.consume(input)
          return result if result
        end

        nil
      end

      # Returns true when at least one alternative matches +input+.
      def match?(input)
        !consume(input).nil?
      end
    end
  end
end
