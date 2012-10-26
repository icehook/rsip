module RSIP
  module Message
    class Message < Storable

      field :data => String

      def initialize(data = nil)
        @data = data
      end

      def parse
        result = Parser.parse_message self

        if result['request']
          SIPRequest.new self, result['request']
        elsif result['response']
          SIPResponse.new self, result['response']
        else
          raise SIPError.new 'Bad Message Type'
        end
      end

      class << self
        def encode(s)
          s.encode('UTF-8', :invalid => :replace)
        end
      end

    end
  end
end
