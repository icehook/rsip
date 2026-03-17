module RSIP
  module Message
    module Header
      class GenericHeader
        DEFAULT_NAME = 'Generic-Header'

        attr_accessor :key, :value, :line_number, :parsed, :format
        attr_writer :parsed_value

        def initialize(key, value = nil, parsed_value = nil, options = {})
          options = options.with_indifferent_access
          @key = key
          @value = value
          @parsed_value = parsed_value
          @line_number = options[:line_number]
          @parsed = options[:parsed] || false

          @format = if options[:format] == 'standard' || (@key && STANDARD_FORMAT.keys.include?(@key.downcase))
                      'standard'
                    elsif options[:format] == 'compact' || (@key && COMPACT_FORMAT.keys.include?(@key.downcase))
                      'compact'
                    else
                      'standard'
                    end
        end

        def default_name
          DEFAULT_NAME
        end

        def compact_name
          nil
        end

        def parsed?
          @parsed || @parsed_value ? true : false
        end

        def parsed_value
          unless parsed?
            @parsed_value = self.class.parse_value @value
            @parsed = true
          end

          @parsed_value
        end

        def serialize
          "#{@key}: #{@value}" if @key
        end

        class << self
          def build_from_full(full, options = {}); end

          def build_from_parts(parts, options = {}); end

          def parse_value(v, _options = {})
            ParsedValue.new v if v
          end
        end
      end
    end
  end
end
