module RSIP
  module Transport
    class UDP
      class MessageTooLargeError < StandardError; end

      DEFAULT_MTU = 1300

      attr_reader :bind_host, :bind_port, :mtu

      def initialize(bind_host = nil, bind_port = nil, options = {})
        options = (options || {}).with_indifferent_access
        @bind_host = bind_host || "0.0.0.0"
        @bind_port = bind_port || 0
        @mtu = options[:mtu] || DEFAULT_MTU
        @socket = nil
      end

      def send_datagram(payload, host, port)
        data = payload.to_s
        if data.bytesize > @mtu
          raise MessageTooLargeError, "UDP payload exceeds MTU (#{data.bytesize} > #{@mtu})"
        end

        socket.send(data, 0, host, port)
      end

      def receive_datagram(max_bytes = 65535)
        data, remote = socket.recvfrom(max_bytes)
        {
          :data => data,
          :host => remote[3],
          :port => remote[1]
        }
      end

      def local_address
        local = socket.addr
        {
          :host => local[3],
          :port => local[1]
        }
      end

      def close
        return unless @socket
        return if @socket.closed?

        @socket.close
      end

      private

      def socket
        @socket ||= begin
          require "socket"
          s = UDPSocket.new
          s.bind(@bind_host, @bind_port)
          s
        end
      end
    end
  end
end
