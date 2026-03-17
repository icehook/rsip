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
        base_regexp = to_regexp
        anchored = Regexp.new("\\A(?:#{base_regexp.source})\\z", base_regexp.options)
        !!(input.to_s =~ anchored)
      end

      # Attempts to consume a prefix of +input+ that matches all elements in order.
      # Returns [matched_string, remaining_string] on success, or nil on failure.
      def consume(input)
        return nil if input.nil?

        str = input.to_s
        re = Regexp.new("\\A(?:#{to_regexp.source})", to_regexp.options)
        m = re.match(str)
        return nil unless m

        [m[0], str[m[0].length..]]
      end

      # Returns a non-capturing Regexp that is the concatenation of each element's
      # pattern, suitable for embedding inside larger composite patterns.
      def to_regexp
        regexps = @elements.map { |e| e.to_regexp }
        combined_source = regexps.map(&:source).join
        combined_options = regexps.inject(0) { |opts, r| opts | r.options }
        Regexp.new("(?:#{combined_source})", combined_options)
      end
    end
  end
end
