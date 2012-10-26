 module RSIP
  module Message
    module Header

      class ParsedValue < Storable
        field :object => Object

        def initialize(object)
          @object = object
        end

      end

    end
  end
end