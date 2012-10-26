module RSIP
  module Message
    class SIPResponse < Storable
      extend Message::Builder

      field :data => String
      field :heading => Hash
      field :headers => Array
      field :attributes => Hash

      def initialize(data = nil, heading = nil, headers = nil)
        @data = data
        @heading = heading
        @headers = headers
      end

      def version
        @attributes['version']
      end

      def status
        @attributes['status']
      end

      def reason
        @attributes['reason']
      end

      def no_reply!
        @attributes['no_reply'] = true
      end

      def no_reply?
        @attributes.has_key?('no_reply') && @attributes['no_reply']
      end

      def self.build(attributes)
        data = "SIP/#{attributes['version']} #{attributes['status']} #{attributes['reason']}\r\n#{self.build_headers(attributes['headers'])}\r\n\r\n"
        message = Message::Message.new(data)
        SIPResponse.new(message, attributes)
      end

    end
  end
end
