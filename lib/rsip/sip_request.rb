module RSIP
  class SIPRequest < Storable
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

    def method
      @attributes['method']
    end

    def request_uri
      Message::Parser.value_to_sip_uri @attributes['uri']
    end

    def headers
      @attributes['headers']
    end

    def headers(key)
      @attributes['headers'][key.to_s]
    end

    def prefix(regexp = /^(.+\W{1})/)
      self.request_uri.user.prefix(regexp)
    end

    def dialcode(regexp = /([\s\-\+a-zA-Z0-9]*)$/)
      self.request_uri.user.dialcode(regexp)
    end

    def rn
      self.request_uri.rn
    end

    def npdi
      self.request_uri.npdi
    end

    def call_id
      @attributes['headers'].has_key?('call-id') ? @attributes['headers']['call-id']['full'] : nil
    end

    def ani(regexp = /(.*)/)
      ['p-charge-info', 'p-preferred-identity', 'p-asserted-identity', 'from'].each do |k|
        header = self.headers(k)
        if header && header['parts'] && header['parts']['uri']
          uri = Message::Parser.value_to_sip_uri(header['parts']['uri'])
          if uri.user
            return uri.user.dialcode(regexp)
          end
        end
      end
    end

    def build_sip_response(status_code, options = Builder.default_sip_response_options)
      Builder.build_sip_response self, status_code, options
    end

  end
end

