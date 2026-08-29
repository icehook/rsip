module RSIP
  module Resolver
    # Implements the RFC 3263 Section 4.1 transport selection algorithm.
    #
    # Steps performed by select_transport:
    #   1. URI transport parameter or sips scheme => use that transport directly
    #   2. Numeric IP with no port   => use default port, skip DNS
    #   3. Numeric IP with port      => use that port directly
    #   4. Explicit port in URI      => A/AAAA lookups at that port
    #   5. NAPTR query for domain    => determines transport + SRV target
    #   6. SRV fallback per supported transport
    #   7. A/AAAA fallback at default port
    #
    # RFC 3263 Section 4.1: transport selection for SIP URIs.
    # RFC 3261 Section 19.1: sips: scheme requires TLS.
    #
    # @example
    #   selector = RSIP::Resolver::TransportSelector.new
    #   result   = selector.select_transport("sip:user@example.com", [:udp, :tcp])
    #   # => { transport: "tcp", port: 5060, servers: [...] }
    class TransportSelector
      # Default set of supported transports ordered by preference per RFC 3263.
      # @return [Array<Symbol>]
      DEFAULT_SUPPORTED_TRANSPORTS = %i[udp tcp tls sctp].freeze

      # Initialize with an optional resolver backend (useful for testing).
      #
      # RFC 3263 Section 4: resolver options control DNS backend and transport preferences.
      #
      # @param options [Hash] options forwarded to RSIP::Message::Resolver.resolve
      # @option options [Object] :backend custom resolver backend
      # @option options [Boolean] :prefer_resolv_backend use Ruby stdlib Resolv instead of dnsresolver
      def initialize(options = {})
        @options = (options || {}).with_indifferent_access
      end

      # Select transport and candidate servers for a SIP URI following RFC 3263 Section 4.1.
      #
      # RFC 3263 Section 4.1: transport selection algorithm.
      # RFC 3263 Section 4.2: determining port and IP address from DNS results.
      #
      # @param uri [String, RSIP::Message::SIPURI] the SIP URI to resolve
      # @param supported_transports [Array<Symbol>] ordered list of transports the caller supports,
      #   e.g. [:udp, :tcp, :tls]. Defaults to [:udp, :tcp, :tls, :sctp] when nil or empty.
      # @return [Hash, nil] a hash with keys :transport (String), :port (Integer), and
      #   :servers (Array of Hashes with :host and :port keys), or nil when no candidates found.
      def select_transport(uri, supported_transports = nil)
        resolve_options = @options.dup
        if supported_transports && !supported_transports.empty?
          resolve_options[:supported_transports] = supported_transports
        end

        candidates = RSIP::Message::Resolver.resolve(uri, resolve_options)
        return nil if candidates.nil? || candidates.empty?

        primary = candidates.first
        servers = candidates.collect { |c| { :host => c[:host], :port => c[:port].to_i } }

        {
          :transport => primary[:transport].to_s,
          :port      => primary[:port].to_i,
          :servers   => servers
        }
      end

      # Resolves a SIP URI and returns the first available server through a
      # failover cache.  Combines {#select_transport} with
      # {RSIP::Resolver::FailoverCache#get_next_server} for the RFC 3263
      # Section 5 failover sequence.
      #
      # If all servers from the primary transport are unavailable, this method
      # falls back to the next supported transport.  Returns nil when no
      # candidate is found or all candidates are unavailable.
      #
      # @param uri [String, RSIP::Message::SIPURI] the SIP URI to resolve
      # @param failover_cache [RSIP::Resolver::FailoverCache] cache tracking
      #   failed servers
      # @param supported_transports [Array<Symbol>] ordered list of transports
      #   the caller supports, e.g. [:udp, :tcp, :tls]
      # @return [Hash{Symbol => String, Integer}, nil] hash with +:transport+
      #   (String), +:host+ (String), and +:port+ (Integer) keys, or nil when
      #   no target is available
      def resolve_failover(uri, failover_cache, supported_transports = nil)
        support = supported_transports || DEFAULT_SUPPORTED_TRANSPORTS

        support.each do |transport|
          result = select_transport(uri, [transport])
          next unless result

          available = failover_cache.get_next_server(result[:servers])
          if available
            return {
              :transport => result[:transport],
              :host      => available[:host],
              :port      => available[:port]
            }
          end
        end

        nil
      end
    end
  end
end
