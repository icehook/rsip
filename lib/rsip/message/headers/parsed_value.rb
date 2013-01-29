 module RSIP
  module Message
    module Header

      class ParsedValue

        attr_accessor :object

        def initialize(object)
          @object = object
        end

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