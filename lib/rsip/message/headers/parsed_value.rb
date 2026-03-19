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

        # Converts the wrapped value to a plain Ruby data structure.
        #
        # {SIPURI} instances are converted via {SIPURI#to_h}, {SIPURI::SIPUser}
        # instances via {SIPURI::SIPUser#to_h}, Arrays are recursively mapped,
        # and Hashes have their values recursively converted. All other values
        # (Integer, String, nil) are returned as-is. This makes the result safe
        # for JSON serialization or comparison in tests.
        #
        # @return [Hash, Array, Integer, String, nil] plain Ruby value
        def to_plain
          _deep_to_plain(@object)
        end

        private

        def _deep_to_plain(obj)
          case obj
          when RSIP::Message::SIPURI        then obj.to_h
          when RSIP::Message::SIPURI::SIPUser then obj.to_h
          when Array then obj.map { |o| _deep_to_plain(o) }
          when Hash  then obj.transform_values { |v| _deep_to_plain(v) }
          else obj
          end
        end
      end
    end
  end
end
