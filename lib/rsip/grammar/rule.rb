module RSIP
  module Grammar
    # Represents a named ABNF rule that wraps another grammar element.
    # A Rule associates a name (e.g., "Method", "SIP-Version") with its
    # definition (a Token, Choice, Sequence, or another Rule), enabling
    # readable composition and reuse of grammar components.
    #
    # RFC 3261 Section 25 / RFC 2234 s.2 rule naming conventions.
    class Rule
      attr_reader :name, :definition

      def initialize(name, definition)
        raise ArgumentError, "Rule name must be a String" unless name.is_a?(String)
        raise ArgumentError, "Rule definition must respond to consume" unless definition.respond_to?(:consume)

        @name = name
        @definition = definition
      end

      # Delegates to the underlying definition.
      # Returns [matched_string, remaining_string] on success, or nil on failure.
      def consume(input)
        @definition.consume(input)
      end

      # Returns true when +input+ starts with a match for this rule.
      def match?(input)
        !consume(input).nil?
      end
    end
  end
end
