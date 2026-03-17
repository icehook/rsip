module RSIP
  module Grammar
    # Represents a single ABNF token: a literal string or a character-class regexp.
    #
    # Examples (RFC 3261 Section 25):
    #   Token.new("INVITE")             # anonymous literal token
    #   Token.new(:WSP, /[ \t]/)        # named character-class token
    #   Token.new(:CRLF, "\r\n")        # named literal token
    class Token
      attr_reader :name, :pattern

      # @param name_or_pattern [Symbol, String, Regexp]
      #   When called with one argument: the literal string or Regexp that defines
      #   the token (the token has no name).
      #   When called with two arguments: the symbolic name followed by the pattern.
      # @param pattern [String, Regexp, nil]
      def initialize(name_or_pattern, pattern = nil)
        if pattern.nil?
          @name = nil
          @pattern = name_or_pattern
        else
          @name = name_or_pattern
          @pattern = pattern
        end
      end

      # Returns true when +input+ is fully matched by this token's pattern.
      def match?(input)
        anchored = Regexp.new("\\A(?:#{to_regexp.source})\\z", to_regexp.options)
        !!(input.to_s =~ anchored)
      end

      # Returns a Regexp derived from the token's pattern, suitable for embedding
      # inside larger composite patterns (Choice, Sequence).
      def to_regexp
        case @pattern
        when Regexp
          @pattern
        when String
          /#{Regexp.escape(@pattern)}/
        else
          raise RSIP::SIPParserError, "Token pattern must be a String or Regexp, got #{@pattern.class}"
        end
      end
    end
  end
end
