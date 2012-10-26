 module RSIP
  module Message
    module Header

      class GenericHeader < Storable
        class << self

          def default_name
            'Generic-Header'
          end

          def compact_name
            nil
          end

          def build_from_full(full, options = {})

          end

          def build_from_parts(parts, options = {})

          end

          def parse_value(v, options = {})
            ParsedValue.new v if v
          end

        end

        field :key => String
        field :value => String
        field :format => String
        field :value => String
        field :line_Number => Integer
        field :parsed_value do |parsed_value|
          parsed_value.to_hash if parsed_value
        end

        def postprocess
          if @parsed_value && @parsed_value.is_a?(Hash)
            @parsed_value = ParsedValue.from_hash @parsed_value
          end
        end

        def initialize(key, value = nil, parsed_value = nil, options = {})
          @key = key
          @value = value
          @parsed_value = parsed_value
          @line_number = options['line_number']

          if options['format'] == 'standard' || (@key && STANDARD_FORMAT.keys.include?(@key.downcase))
            @format = 'standard'
          elsif options['format'] == 'compact' || (@key && COMPACT_FORMAT.keys.include?(@key.downcase))
            @format = 'compact'
          else
            @format = 'standard'
          end
        end

        def parse
          klass = STANDARD_FORMAT[key.downcase]

          if klass
            parsed_value = klass.send(:parse_value, @value)
            klass.send :new, @key, @value, parsed_value, { 'format' => @format }
          else
            parsed_value = self.class.parse_value(@value)
            self.class.new @key, @value, parsed_value, { 'format' => @format }
          end
        end

        def serialize

        end

      end
    end
  end
end