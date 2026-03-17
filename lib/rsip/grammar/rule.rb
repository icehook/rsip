module RSIP
  module Grammar
    # A named ABNF rule (RFC 3261 Section 25 / RFC 2234 Section 2).
    #
    # A Rule wraps any matchable definition (Token, Choice, Sequence, or another
    # Rule) under a symbolic name that documents its RFC origin.
    #
    # Example:
    #   method = Rule.new(:Method, Choice.new(Token.new("INVITE"), Token.new("BYE")))
    #   method.match?("INVITE")  # => true
    #   method.match?("FOO")     # => false
    class Rule
      attr_reader :name, :definition

      # @param name       [Symbol, String] the ABNF rule name (e.g., :Method, "SIP-Version")
      # @param definition [#match?, #to_regexp] the rule body
      def initialize(name, definition)
        @name = name
        @definition = definition
      end

      # Returns true when +input+ is fully matched by the rule's definition.
      def match?(input)
        @definition.match?(input)
      end

      # Delegates to the definition's Regexp, enabling Rule objects to be nested
      # inside Choice and Sequence combinators.
      def to_regexp
        @definition.to_regexp
      end
    end
  end
end
