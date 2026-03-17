module RSIP
  module Grammar
    # Represents an ABNF concatenation combinator (sequence of rules).
    # All elements must match in order, each consuming its portion of the
    # input before the next element is attempted.
    # Supports arbitrary nesting of Token, Rule, Choice, and other Sequence elements.
    #
    # RFC 2234 s.3.1: "Rule1 Rule2" -- concatenation, left to right.
    class Sequence
      attr_reader :elements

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
      def match?(input)
        !consume(input).nil?
      end
    end
  end
end
