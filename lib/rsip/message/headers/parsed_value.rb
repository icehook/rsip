module RSIP
  module Message
    module Header
      # Wraps the structured result of parsing a raw SIP header value.
      #
      # Each {GenericHeader} stores a lazily-evaluated ParsedValue that holds
      # the parsed representation (Hash, Array, Integer, String, or SIPURI)
      # returned by the header class's {GenericHeader.parse_value} method.
      class ParsedValue
        # @return [Object] the parsed value object (type depends on header class)
        attr_accessor :object

        # @param object [Object] structured value returned by a header's {GenericHeader.parse_value}
        def initialize(object)
          @object = object
        end

        # Extracts all {SIPURI} objects from the wrapped value.
        # Handles both single values and enumerables (e.g., Contact header with multiple URIs).
        # Delegates conversion to {Parser.value_to_sip_uri}.
        #
        # @return [Array<SIPURI>] array of parsed SIP URIs; empty when none can be extracted
        def to_sip_uris
          uris = []

          if @object && @object.respond_to?(:each)
            @object.each { |o| uris << Message::Parser.value_to_sip_uri(o) }
          elsif @object
            uris << Message::Parser.value_to_sip_uri(@object)
          end

          uris.compact!

          uris
        end
      end
    end
  end
end
