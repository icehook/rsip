module RSIP
  module Grammar
    # Represents a single ABNF terminal token.
    # Supports literal string matching and character-class (Regexp) matching.
    # Used as the atomic building block for Rule, Choice, and Sequence.
    #
    # RFC 3261 Section 25 / RFC 2234 terminal value references.
    class Token
      attr_reader :value

      def initialize(value)
        unless value.is_a?(String) || value.is_a?(Regexp)
          raise ArgumentError, "Token value must be a String or Regexp"
        end

        @value = value
      end

      # Attempts to consume a prefix of +input+ that matches this token.
      # Returns [matched_string, remaining_string] on success, or nil on failure.
      # RFC 2234 s.2.3: terminal values are case-sensitive unless noted otherwise.
      def consume(input)
        return nil if input.nil?

        str = input.to_s

        case @value
        when String
          return nil unless str.start_with?(@value)

          [@value, str[@value.length..]]
        when Regexp
          m = @value.match(str)
          return nil unless m && m.begin(0) == 0

          [m[0], str[m[0].length..]]
        end
      end

      # Returns true when +input+ starts with a match for this token.
      def match?(input)
        !consume(input).nil?
      end
    end
  end
end
