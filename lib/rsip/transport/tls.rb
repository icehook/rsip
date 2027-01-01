require "openssl"

module RSIP
  module Transport
    # TLS transport for SIP over SSL-wrapped TCP connections.
    #
    # Implements RFC 3261 Section 18.1.2 (TCP) over TLS by wrapping each TCPSocket
    # in an OpenSSL::SSL::SSLSocket. Inherits TCP's connection pooling, message
    # framing (Content-Length), and per-socket buffer management.
    #
    # The default SSL context uses VERIFY_PEER mode. A custom context can be
    # supplied via the +:ssl_context+ option to configure certificate stores,
    # client certificates, or alternative verification modes.
    #
    # @example Using TLS with default (VERIFY_PEER) context
    #   tls = RSIP::Transport::TLS.new
    #   tls.send_message(request, "proxy.example.com", 5061)
    #
    # @example Using TLS with VERIFY_NONE for testing
    #   ctx = OpenSSL::SSL::SSLContext.new
    #   ctx.verify_mode = OpenSSL::SSL::VERIFY_NONE
    #   tls = RSIP::Transport::TLS.new(:ssl_context => ctx)
    #
    # @example Using a custom connector (bypasses SSL wrapping)
    #   tls = RSIP::Transport::TLS.new(:connector => lambda { |h, p| ... })
    #
    # @see RSIP::Transport::TCP Base class for connection pooling and message framing
    class TLS < TCP
      # Initialize a TLS transport.
      #
      # @param options [Hash] initialization options
      # @option options [OpenSSL::SSL::SSLContext] :ssl_context SSL context for wrapping
      #   connections. Defaults to a context with VERIFY_PEER.
      # @option options [Integer] :read_size buffer size for readpartial (passed to TCP)
      # @option options [Proc] :connector custom socket factory (passed to TCP)
      def initialize(options = {})
        options = (options || {}).with_indifferent_access
        @ssl_context = _build_ssl_context(options[:ssl_context])
        super(options)
      end

      private

      # Build a TLS-wrapped socket connected to +host+:+port+.
      #
      # Creates a plain TCPSocket, then wraps it with OpenSSL::SSL::SSLSocket
      # using the configured SSL context. Calls +connect+ to perform the TLS
      # handshake. The raw descriptor belongs to the SSL socket once wrapping
      # starts (sync_close), so closing the SSL socket releases it on success;
      # a failed handshake or identity check closes the raw socket here instead
      # of leaking a connected descriptor.
      #
      # RFC 6125 Section 6: the peer name is checked against the certificate
      # before the connection is handed to the caller.
      #
      # @param host [String] remote hostname or IP address
      # @param port [Integer] remote port
      # @return [OpenSSL::SSL::SSLSocket] connected SSL socket
      # @raise [OpenSSL::SSL::SSLError] when the handshake or identity check fails
      def _build_socket(host, port)
        require "socket"
        raw = TCPSocket.new(host, port)
        ssl = OpenSSL::SSL::SSLSocket.new(raw, @ssl_context)
        ssl.sync_close = true
        ssl.hostname = host
        ssl.connect
        ssl.post_connection_check(host)
        ssl
      rescue StandardError
        raw.close if raw && !raw.closed?
        raise
      end

      # Build the default SSL context with VERIFY_PEER, or return a user-supplied one.
      #
      # @param ctx [OpenSSL::SSL::SSLContext, nil] user-supplied context
      # @return [OpenSSL::SSL::SSLContext] the context to use
      def _build_ssl_context(ctx = nil)
        return ctx if ctx

        ctx = OpenSSL::SSL::SSLContext.new
        ctx.verify_mode = OpenSSL::SSL::VERIFY_PEER
        ctx
      end
    end
  end
end
