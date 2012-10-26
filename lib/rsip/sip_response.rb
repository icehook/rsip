module RSIP
  class SIPResponse < Storable
    extend Builder

    field :attributes => Hash
    field :message do |message|
      message.to_hash if message
    end

    def postprocess
      if @message && @message.is_a?(Hash)
        @message = Message::Message.from_hash @message
      end
    end

    def initialize(message = nil, attributes = {})
      @message = message
      @attributes = attributes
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
