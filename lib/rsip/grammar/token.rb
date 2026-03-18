module RSIP
  module Grammar
    # Represents a single ABNF terminal token.
    # Supports literal string matching and character-class (Regexp) matching.
    # Used as the atomic building block for {Rule}, {Choice}, and {Sequence}.
    #
    # RFC 3261 Section 25 / RFC 2234 Section 2.3: terminal values are the
    # leaves of an ABNF grammar and are specified as case-sensitive strings or
    # character ranges.
    class Token
      # @return [String, Regexp] the literal string or character-class pattern for this token
      attr_reader :value

      # @param value [String, Regexp] literal string or character-class Regexp for this token
      # @raise [ArgumentError] if value is not a String or Regexp
      def initialize(value)
        unless value.is_a?(String) || value.is_a?(Regexp)
          raise ArgumentError, "Token value must be a String or Regexp"
        end

        @value = value
      end

      # Attempts to consume a prefix of +input+ that matches this token.
      # Returns [matched_string, remaining_string] on success, or nil on failure.
      # RFC 2234 Section 2.3: terminal values are case-sensitive unless noted otherwise.
      #
      # @param input [String, nil] input string to consume from
      # @return [Array<String>, nil] two-element array of [matched, remaining], or nil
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
      # @param input [String, nil] input string
      # @return [Boolean]
      def match?(input)
        !consume(input).nil?
      end
    end
  end
end
