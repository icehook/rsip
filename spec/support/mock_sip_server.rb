require "socket"
require "timeout"

module SpecSupport
  class MockSIPServer
    attr_reader :udp_port, :tcp_port, :received_udp, :received_tcp

    def initialize(response_payload = nil)
      @response_payload = response_payload || _default_response
      @received_udp = []
      @received_tcp = []
      @udp_thread = nil
      @tcp_thread = nil
      @udp_socket = nil
      @tcp_server = nil
    end

    def start
      _start_udp
      _start_tcp
      self
    end

    def stop
      @udp_socket.close if @udp_socket && !@udp_socket.closed?
      @tcp_server.close if @tcp_server && !@tcp_server.closed?
      @udp_thread.kill if @udp_thread && @udp_thread.alive?
      @tcp_thread.kill if @tcp_thread && @tcp_thread.alive?
    end

    private

    def _start_udp
      @udp_socket = UDPSocket.new
      @udp_socket.bind("127.0.0.1", 0)
      @udp_port = @udp_socket.addr[1]

      @udp_thread = Thread.new do
        loop do
          begin
            data, remote = @udp_socket.recvfrom(65535)
            @received_udp << data
            @udp_socket.send(@response_payload, 0, remote[3], remote[1])
          rescue IOError, Errno::EBADF
            break
          end
        end
      end
    end

    def _start_tcp
      @tcp_server = TCPServer.new("127.0.0.1", 0)
      @tcp_port = @tcp_server.addr[1]

      @tcp_thread = Thread.new do
        loop do
          begin
            client = @tcp_server.accept
          rescue IOError, Errno::EBADF
            break
          end

          begin
            data = client.readpartial(65535)
            @received_tcp << data
            client.write(@response_payload)
          ensure
            client.close unless client.closed?
          end
        end
      end
    end

    def _default_response
      "SIP/2.0 200 OK\r\n" \
        "Via: SIP/2.0/UDP proxy.example.com:5060;branch=z9hG4bKresp1\r\n" \
        "From: <sip:alice@example.com>;tag=1\r\n" \
        "To: <sip:bob@example.com>;tag=2\r\n" \
        "Call-ID: integ-1@example.com\r\n" \
        "CSeq: 1 OPTIONS\r\n" \
        "Content-Length: 0\r\n\r\n"
    end
  end
end
