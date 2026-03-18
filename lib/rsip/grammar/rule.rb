module RSIP
  module Grammar
    # Represents a named ABNF rule that wraps another grammar element.
    # A Rule associates a name (e.g., "Method", "SIP-Version") with its
    # definition (a Token, Choice, Sequence, or another Rule), enabling
    # readable composition and reuse of grammar components.
    #
    # RFC 3261 Section 25 / RFC 2234 Section 2: rule naming conventions.
    # RFC 2234 Section 2: "Rules are named, can reference other rules by name."
    class Rule
      # @return [String] the ABNF rule name (e.g., "Method", "SIP-Version")
      # @return [Token, Choice, Sequence, Rule] the underlying grammar element
      attr_reader :name, :definition

      # @param name [String] ABNF rule name
      # @param definition [#consume] grammar element implementing the consume interface
      # @raise [ArgumentError] if name is not a String or definition does not respond to consume
      def initialize(name, definition)
        raise ArgumentError, "Rule name must be a String" unless name.is_a?(String)
        raise ArgumentError, "Rule definition must respond to consume" unless definition.respond_to?(:consume)

        @name = name
        @definition = definition
      end

      # Delegates to the underlying definition.
      # Returns [matched_string, remaining_string] on success, or nil on failure.
      # RFC 2234 Section 2: rule definitions are reusable grammar components.
      #
      # @param input [String, nil] input string to consume from
      # @return [Array<String>, nil] two-element array [matched, remaining], or nil
      def consume(input)
        @definition.consume(input)
      end

      # Returns true when +input+ starts with a match for this rule.
      # @param input [String, nil] input string
      # @return [Boolean]
      def match?(input)
        !consume(input).nil?
      end
    end
  end
end
