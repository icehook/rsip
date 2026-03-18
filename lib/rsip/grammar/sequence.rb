module RSIP
  module Grammar
    # Represents an ABNF concatenation combinator (sequence of rules).
    # All elements must match in order, each consuming its portion of the
    # input before the next element is attempted.
    # Supports arbitrary nesting of {Token}, {Rule}, {Choice}, and other {Sequence} elements.
    #
    # RFC 2234 Section 3.1: "Rule1 Rule2" -- concatenation, left to right.
    # RFC 2234 Section 3.1: all elements must match for the sequence to succeed.
    class Sequence
      # @return [Array<Token, Rule, Choice, Sequence>] ordered list of grammar elements
      attr_reader :elements

      # @param elements [Array<#consume>] one or more grammar elements to match in sequence
      # @raise [ArgumentError] if no elements given or any element does not respond to consume
      def initialize(*elements)
        raise ArgumentError, "Sequence requires at least one element" if elements.empty?

        elements.each do |el|
          unless el.respond_to?(:consume)
            raise ArgumentError, "Each element must respond to consume"
          end
        end

        @elements = elements
      end

      # Attempts to consume each element in order.
      # Returns [full_matched_string, remaining_string] only when every element
      # succeeds, otherwise returns nil.
      # RFC 2234 Section 3.1: all elements must match for the concatenation to succeed.
      #
      # @param input [String, nil] input string to consume from
      # @return [Array<String>, nil] two-element array [matched, remaining], or nil
      def consume(input)
        matched = ""
        remaining = input.to_s

        @elements.each do |element|
          result = element.consume(remaining)
          return nil unless result

          matched += result[0]
          remaining = result[1]
        end

        [matched, remaining]
      end

      # Returns true when all elements match consecutively in +input+.
      # @param input [String, nil] input string
      # @return [Boolean]
      def match?(input)
        !consume(input).nil?
      end
    end
  end
end
