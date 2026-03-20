module RSIP
  module Transport
    class WebSocket
      attr_reader :url

      def initialize(url = nil, options = {})
        options = (options || {}).with_indifferent_access
        @url = url
        @client_factory = options[:client_factory]
        @client = nil
      end

      def connect(url = nil)
        target_url = url || @url
        raise ArgumentError, "WebSocket URL is required" if target_url.nil? || target_url.to_s.empty?

        if @client && connected?
          return @client
        end

        @client = client_factory.call(target_url)
      end

      def send_message(message)
        connect
        @client.write(message.to_s)
      end

      def receive_message
        connect
        frame = @client.read
        frame.nil? ? nil : frame.to_s
      end

      def connected?
        return false unless @client

        return !@client.closed? if @client.respond_to?(:closed?)

        true
      end

      def close
        return unless @client

        @client.close if @client.respond_to?(:close)
        @client = nil
      end

      private

      def client_factory
        @client_factory ||= lambda do |target_url|
          begin
            require "async/websocket/client"
          rescue LoadError
            raise LoadError, "async-websocket client support is unavailable"
          end

          Async::WebSocket::Client.connect(URI.parse(target_url))
        end
      end
    end
  end
end
