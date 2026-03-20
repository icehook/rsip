module RSIP
  module Transport
    class TCP
      DEFAULT_READ_SIZE = 4096

      def initialize(options = {})
        options = (options || {}).with_indifferent_access
        @read_size = options[:read_size] || DEFAULT_READ_SIZE
        @connector = options[:connector] || lambda { |host, port| _build_socket(host, port) }
        @connections = {}
        @buffers = {}
      end

      def connect(host, port)
        key = _connection_key(host, port)
        existing = @connections[key]
        if existing
          if existing.respond_to?(:closed?)
            return existing unless existing.closed?
          else
            return existing
          end
        end

        socket = @connector.call(host, port)
        @connections[key] = socket
        @buffers[socket.object_id] ||= ""
        socket
      end

      def send_message(message, host, port)
        socket = connect(host, port)
        socket.write(message.to_s)
        socket
      end

      def receive_message(socket)
        _buffer_for(socket)

        loop do
          parsed = _extract_one_message(socket)
          return parsed if parsed

          begin
            chunk = socket.readpartial(@read_size)
            _buffer_for(socket) << chunk
          rescue EOFError
            # EOF with no complete frame available means no more messages.
            return _extract_one_message(socket)
          end
        end
      end

      def close_connection(host, port)
        key = _connection_key(host, port)
        socket = @connections.delete(key)
        return unless socket

        @buffers.delete(socket.object_id)
        socket.close unless socket.closed?
      end

      def close_all
        @connections.each_value do |socket|
          socket.close unless socket.closed?
        end
        @connections.clear
        @buffers.clear
      end

      private

      def _build_socket(host, port)
        require "socket"
        TCPSocket.new(host, port)
      end

      def _connection_key(host, port)
        "#{host}:#{port}"
      end

      def _buffer_for(socket)
        @buffers[socket.object_id] ||= ""
      end

      def _extract_one_message(socket)
        buffer = _buffer_for(socket)
        header_end = buffer.index("\r\n\r\n")
        return nil unless header_end

        headers = buffer[0...header_end]
        m = headers.match(/\A(?:.|\r|\n)*?\r\nContent-Length:\s*(\d+)\b/im)
        content_length = m ? m[1].to_i : 0

        total_size = header_end + 4 + content_length
        return nil if buffer.bytesize < total_size

        message = buffer.byteslice(0, total_size)
        remaining = buffer.byteslice(total_size..-1)
        @buffers[socket.object_id] = remaining ? remaining : ""
        message
      end
    end
  end
end
