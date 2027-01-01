module RSIP
  module Message
    module Header
      # Base class for all SIP header field objects.
      #
      # Stores the raw header key and value, and performs lazy parsing of the value
      # into a structured {ParsedValue} on first access via {#parsed_value}.
      # Subclasses override {.parse_value} to provide type-specific parsing.
      #
      # @example Access a header
      #   header = message.headers_by_key("via").first
      #   header.key           # => "Via"
      #   header.value         # => "SIP/2.0/UDP proxy.example.com;branch=z9hG4bK776asdhds"
      #   header.parsed_value  # => #<ParsedValue @object={...}>
      class GenericHeader
        # Default name returned when the subclass does not override {#default_name}.
        DEFAULT_NAME = "Generic-Header"

        # @return [String] raw header field name as it appears in the message
        # @return [String, nil] raw header field value as it appears in the message
        # @return [Integer, nil] 0-based line number in the original message (for ordering)
        # @return [Boolean] true when the value has already been parsed
        # @return [String] "standard" or "compact" header format
        attr_accessor :key, :value, :line_number, :parsed, :format
        # @return [ParsedValue, nil]
        attr_writer :parsed_value

        # @param key [String] raw header field name
        # @param value [String, nil] raw header field value
        # @param parsed_value [ParsedValue, nil] pre-parsed value (optional)
        # @param options [Hash] additional options
        # @option options [Integer] :line_number position of this header in the raw message
        # @option options [Boolean] :parsed (false) mark value as already parsed
        # @option options [String] :format ("standard") "standard" or "compact"
        def initialize(key, value = nil, parsed_value = nil, options = {})
          options = options.with_indifferent_access
          @key = key
          @value = value
          @parsed_value = parsed_value
          @line_number = options[:line_number]
          @parsed = options[:parsed] || false

          @format = if options[:format] == "standard" || (@key && STANDARD_FORMAT.keys.include?(@key.downcase))
                      "standard"
                    elsif options[:format] == "compact" || (@key && COMPACT_FORMAT.keys.include?(@key.downcase))
                      "compact"
                    else
                      "standard"
                    end
        end

        # Returns the canonical header name for this header type.
        # Subclasses override this to return their specific name (e.g., "Via", "From").
        # @return [String]
        def default_name
          DEFAULT_NAME
        end

        # Returns the compact header name for this header type, or nil if none.
        # @return [String, nil]
        def compact_name
          nil
        end

        # Returns true when the header value has been parsed (or a pre-parsed value was provided).
        # @return [Boolean]
        def parsed?
          @parsed || @parsed_value ? true : false
        end

        # Returns the lazily-parsed value object, parsing on first access.
        # Calls {.parse_value} on the raw value string if not yet parsed.
        # @return [ParsedValue, nil]
        def parsed_value
          unless parsed?
            @parsed_value = self.class.parse_value @value
            @parsed = true
          end

          @parsed_value
        end

        # Serializes this header to a "Key: value" string.
        #
        # RFC 3261 Section 7.3: header fields are single lines, so a value that
        # still carries a line break cannot be written without splitting the
        # header in two. Values folded in an inbound message are unfolded before
        # they reach a header object.
        #
        # @return [String, nil] serialized header line, or nil when key is absent
        # @raise [ArgumentError] when the value contains a line break
        def serialize
          return unless @key

          text = @value.to_s
          raise ArgumentError, "#{@key} must not contain a line break" if text.include?("\r") || text.include?("\n")

          "#{@key}: #{text}"
        end

        class << self
          # Reserved for future use. Not implemented in the base class.
          # @api private
          def build_from_full(full, options = {}); end

          # Reserved for future use. Not implemented in the base class.
          # @api private
          def build_from_parts(parts, options = {}); end

          # Parses the raw header value string into a {ParsedValue}.
          # Subclasses override this method to provide structured value parsing.
          #
          # @param v [String, nil] raw header value string
          # @param _options [Hash] parsing options (unused in base class)
          # @return [ParsedValue, nil]
          def parse_value(v, _options = {})
            ParsedValue.new v if v
          end
        end
      end
    end
  end
end
