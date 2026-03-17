module RSIP
  module Grammar
    # Concatenation combinator (implicit concatenation in ABNF, RFC 2234 Section 3.1).
    #
    # A Sequence matches an input string when it is exactly the concatenation of
    # its elements in order.  Elements may be Token, Rule, Choice, or nested
    # Sequence objects.
    #
    # Example (RFC 3261 SIP-Version):
    #   Sequence.new(Token.new("SIP"), Token.new("/"), Token.new("2.0"))
    class Sequence
      attr_reader :elements

      # @param elements [Array<#match?, #to_regexp>] one or more matchable objects
      def initialize(*elements)
        if elements.empty?
          raise RSIP::SIPParserError, "Sequence requires at least one element"
        end
        @elements = elements
      end

      # Returns true when +input+ exactly matches the concatenation of all elements.
      def match?(input)
        !!(input.to_s =~ /\A(?:#{to_regexp.source})\z/)
      end

      # Returns a non-capturing Regexp that is the concatenation of each element's
      # pattern, suitable for embedding inside larger composite patterns.
      def to_regexp
        combined = @elements.map { |e| e.to_regexp.source }.join
        /(?:#{combined})/
      end
    end
  end
end
