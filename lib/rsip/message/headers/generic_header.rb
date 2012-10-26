 module RSIP
  module Message
    module Header
      class GenericHeader < Storable

        field :key => String
        field :value => String
        field :format => String
        field :value => String
        field :line_number => Integer
        field :parsed => Boolean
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
          @parsed = options['parsed'] || false

          if options['format'] == 'standard' || (@key && STANDARD_FORMAT.keys.include?(@key.downcase))
            @format = 'standard'
          elsif options['format'] == 'compact' || (@key && COMPACT_FORMAT.keys.include?(@key.downcase))
            @format = 'compact'
          else
            @format = 'standard'
          end
        end

        def default_name
          'Generic-Header'
        end

        def compact_name
          nil
        end

        def parse
          klass = (@format == 'compact') ? COMPACT_FORMAT[key.downcase] : STANDARD_FORMAT[key.downcase]

          if klass
            parsed_value = klass.send(:parse_value, @value)
            klass.send :new, @key, @value, parsed_value, { 'format' => @format, 'line_number' => @line_number, 'parsed' => true }
          else
            parsed_value = self.class.parse_value(@value)
            self.class.new @key, @value, parsed_value, { 'format' => @format, 'line_number' => @line_number, 'parsed' => true }
          end
        end

        def serialize
          [@key, @value].join(': ') if @key
        end

        class << self

          def build_from_full(full, options = {})

          end

          def build_from_parts(parts, options = {})

          end

          def parse_value(v, options = {})
            ParsedValue.new v if v
          end

        end

      end
    end
  end
end