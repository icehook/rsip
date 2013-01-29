 module RSIP
  module Message
    module Header

      class ParsedValue

        attr_accessor :object

        def initialize(object)
          @object = object
        end

        #o = header.parsed_value.object
        #uri = Message::Parser.value_to_sip_uri(o)

      end

    end
  end
end