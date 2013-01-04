 module RSIP
  module Message
    module Header

      class ParsedValue

        attr_accessor :object

        def initialize(object)
          @object = object
        end

      end

    end
  end
end