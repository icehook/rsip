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
    end
  end
end
