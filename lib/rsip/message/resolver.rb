module RSIP
  module Message
    # RFC 3263 DNS-based SIP server location module.
    #
    # Implements the RFC 3263 Section 4 transport-selection algorithm:
    # NAPTR queries determine transport and SRV target; SRV queries provide
    # priority/weight-ordered server lists; A/AAAA provide the final IP addresses.
    #
    # Supported transports: UDP, TCP, SCTP, TLS.
    #
    # RFC 3263 Section 4.1: selecting a transport.
    # RFC 3263 Section 4.2: determining port and IP address.
    # RFC 2782: DNS SRV record format and priority/weight ordering.
    # RFC 3261 Section 18: SIP transport.
    #
    # @example Resolve candidates for a SIP URI
    #   candidates = RSIP::Message::Resolver.resolve("sip:example.com")
    #   # => [{transport: "udp", host: "1.2.3.4", port: 5060, source: "srv"}, ...]
    module Resolver
      extend self

      # Default ports per transport per RFC 3261 Section 18.1 and RFC 3261 Section 26.2.2.
      # UDP/TCP/SCTP use 5060; TLS uses 5061 (RFC 3261 Section 26.2.2).
      # @return [Hash{Symbol => Integer}]
      DEFAULT_PORTS = {
        :udp => 5060,
        :tcp => 5060,
        :sctp => 5060,
        :tls => 5061
      }

      # Maps transports to the DNS SRV service protocol suffix per RFC 2782.
      # TLS uses "_tcp" because SIPS/TLS runs over TCP (RFC 3261 Section 26.2.2).
      # @return [Hash{Symbol => String}]
      TRANSPORT_TO_SRV = {
        :udp => "_udp",
        :tcp => "_tcp",
        :sctp => "_sctp",
        :tls => "_tcp"
      }

      # Maps NAPTR service field values to transport symbols per RFC 3263 Section 4.1.
      # RFC 3263 Section 4.1 Table 1: SIP+D2U => UDP, SIP+D2T => TCP, SIPS+D2T => TLS.
      # @return [Hash{String => Symbol}]
      NAPTR_SERVICE_TO_TRANSPORT = {
        "SIP+D2U" => :udp,
        "SIP+D2T" => :tcp,
        "SIP+D2S" => :sctp,
        "SIPS+D2T" => :tls
      }

      # Resolves a SIP URI to an ordered list of transport candidates.
      #
      # Follows the RFC 3263 Section 4 algorithm:
      # 1. Numeric IP target: return immediately with default/explicit port.
      # 2. Explicit port: A/AAAA lookups at that port (RFC 3263 Section 4.2).
      #    With no transport parameter, a direct connection to the named host is
      #    required (RFC 3263 Section 4.1), so SIP defaults to UDP and SIPS to TLS.
      # 3. Explicit transport parameter or SIPS scheme: SRV then A/AAAA fallback.
      # 4. NAPTR query: select transport from ordered NAPTR records (RFC 3263 Section 4.1).
      # 5. SRV fallback per supported transport then A/AAAA fallback.
      #
      # RFC 3263 Section 4: locating SIP servers.
      # RFC 3261 Section 19.1: SIPS scheme implies TLS.
      #
      # @param uri_or_string [String, SIPURI] SIP URI to resolve
      # @param options [Hash] resolution options
      # @option options [Symbol] :transport override transport (e.g., :tcp)
      # @option options [Array<Symbol>] :supported_transports ordered list of acceptable transports
      # @option options [Object] :backend custom DNS resolver backend
      # @option options [Boolean] :prefer_resolv_backend use Ruby stdlib Resolv instead of dnsresolver
      # @return [Array<Hash>] ordered candidates, each with keys :transport, :host, :port, :source
      def resolve(uri_or_string, options = {})
        options = (options || {}).with_indifferent_access
        uri = Parser.value_to_sip_uri(uri_or_string)
        return [] unless uri

        target = uri.params["maddr"] || uri.host
        return [] if target.nil? || target.empty?

        transport = requested_transport(uri, options)
        backend = options[:backend] || default_backend(options)

        if Resolv::AddressRegex =~ target
          direct = transport || direct_transport(uri)
          return [candidate(direct, target, uri.port || default_port(direct), :numeric_target)]
        end

        if uri.port
          return host_candidates(backend, target, transport || direct_transport(uri), uri.port.to_i, :explicit_port)
        end

        if transport
          return srv_or_host_candidates(backend, uri.schema, target, transport, :naptr_srv)
        end

        naptr_candidates = candidates_from_naptr(backend, uri, target, options)
        return naptr_candidates unless naptr_candidates.empty?

        fallback_transports(uri, options).each do |fallback_transport|
          candidates = srv_or_host_candidates(backend, uri.schema, target, fallback_transport, :srv)
          return candidates unless candidates.empty?
        end

        []
      end

      # Returns the default DNS resolver backend.
      # Uses {Backends::ResolvBackend} when +:prefer_resolv_backend+ is set,
      # otherwise uses {Backends::DNSResolverBackend}.
      #
      # @param options [Hash] options hash
      # @option options [Boolean] :prefer_resolv_backend use Ruby stdlib Resolv
      # @return [Backends::Backend] resolver backend instance
      def default_backend(options = {})
        if options[:prefer_resolv_backend]
          return Backends::ResolvBackend.new
        end

        Backends::DNSResolverBackend.new
      end

      # Determines the requested transport from the URI or options.
      # SIPS scheme always maps to :tls (RFC 3261 Section 26.2.2).
      # The URI transport parameter takes precedence over the options transport.
      #
      # RFC 3263 Section 4.1: if the URI has a transport parameter, use it directly.
      # RFC 3261 Section 19.1: sips: scheme requires TLS.
      #
      # @param uri [SIPURI] parsed SIP URI
      # @param options [Hash] options hash
      # @option options [String, Symbol] :transport fallback transport
      # @return [Symbol, nil] transport symbol (e.g., :udp, :tcp, :tls), or nil when not determinable
      def requested_transport(uri, options = {})
        options = (options || {}).with_indifferent_access

        if uri.schema.to_s.downcase == "sips"
          return :tls
        end

        requested = (uri.params["transport"] || options[:transport]).to_s.downcase
        return nil if requested.empty?

        requested.to_sym
      end

      # Returns the default transport for a direct connection to the target
      # host, used only when the URI names a port or numeric address.
      #
      # RFC 3263 Section 4: a SIP URI with an explicit port and no transport
      # parameter is resolved with a direct lookup, not SRV; UDP is the
      # baseline SIP transport (RFC 3261 Section 18.1). SIPS requires TLS
      # (RFC 3261 Section 26.2.2). Ordinary discovery still runs NAPTR.
      #
      # @param uri [SIPURI] parsed SIP URI
      # @return [Symbol] +:udp+ for sip, +:tls+ for sips
      def direct_transport(uri)
        uri.schema.to_s.downcase == "sips" ? :tls : :udp
      end

      # Returns the ordered list of transports to try when no explicit transport is set.
      # SIPS URIs are restricted to [:tls] (RFC 3261 Section 26.2.2).
      # Non-SIPS URIs use the :supported_transports option or the default set.
      #
      # RFC 3263 Section 4.1: fallback transport order for non-numeric targets.
      #
      # @param uri [SIPURI] parsed SIP URI
      # @param options [Hash] options hash
      # @option options [Array<Symbol>] :supported_transports ordered list of acceptable transports
      # @return [Array<Symbol>] ordered transport symbols
      def fallback_transports(uri, options = {})
        options = (options || {}).with_indifferent_access
        supported = options[:supported_transports] || %i[udp tcp tls sctp]

        if uri.schema.to_s.downcase == "sips"
          %i[tls]
        else
          supported.collect { |t| t.to_sym }
        end
      end

      # Resolves candidates from NAPTR DNS records for the target domain.
      # Filters records by supported transports, sorts by order/preference,
      # and follows each record's SRV replacement to find server addresses.
      #
      # RFC 3263 Section 4.1: NAPTR records specify service (transport) and SRV replacement.
      # RFC 2915: NAPTR record format and field definitions.
      #
      # @param backend [Backends::Backend] DNS resolver backend
      # @param uri [SIPURI] parsed SIP URI
      # @param target [String] domain name to query
      # @param options [Hash] options forwarded from {.resolve}
      # @return [Array<Hash>] ordered candidates; empty when no usable NAPTR records found
      def candidates_from_naptr(backend, uri, target, options = {})
        options = (options || {}).with_indifferent_access
        naptr_records = backend.lookup_naptr(target)
        return [] if naptr_records.nil? || naptr_records.empty?

        supported = fallback_transports(uri, options)

        allowed_records = naptr_records.select do |record|
          service = record[:service].to_s
          transport = NAPTR_SERVICE_TO_TRANSPORT[service]
          next true if service.empty?
          next false if transport.nil?

          supported.include?(transport)
        end

        sorted_records = allowed_records.sort_by do |record|
          [record[:order].to_i, record[:preference].to_i]
        end

        sorted_records.each do |record|
          transport = NAPTR_SERVICE_TO_TRANSPORT[record[:service].to_s]
          transport ||= supported.first
          replacement = record[:replacement].to_s
          next if replacement.empty?

          candidates = records_to_candidates(backend.lookup_srv(replacement), transport, :naptr_srv)
          return candidates unless candidates.empty?
        end

        []
      end

      # Attempts SRV lookup for the target; falls back to A/AAAA when no SRV records exist.
      #
      # RFC 3263 Section 4.2: "_sip._<proto>.<domain>" SRV lookup.
      # RFC 2782: SRV record format.
      # RFC 3261 Section 18.1: SIPS URIs use "_sips._tcp" service name.
      #
      # @param backend [Backends::Backend] DNS resolver backend
      # @param schema [String] URI schema ("sip" or "sips")
      # @param target [String] domain name
      # @param transport [Symbol] transport to use
      # @param srv_source [Symbol] provenance tag for SRV results; +:srv+ for
      #   ordinary discovery, +:naptr_srv+ when a NAPTR record selected the
      #   replacement domain
      # @return [Array<Hash>] ordered candidates
      def srv_or_host_candidates(backend, schema, target, transport, srv_source)
        service = schema.to_s.downcase == "sips" || transport == :tls ? "_sips" : "_sip"
        proto = TRANSPORT_TO_SRV[transport] || "_udp"
        srv_name = "#{service}.#{proto}.#{target}"

        srv_candidates = records_to_candidates(backend.lookup_srv(srv_name), transport, srv_source)
        return srv_candidates unless srv_candidates.empty?

        host_candidates(backend, target, transport, default_port(transport), :host_fallback)
      end

      # Performs A and AAAA DNS lookups for the target and returns candidates.
      #
      # RFC 3263 Section 4.2: A/AAAA lookup when no SRV records are present.
      # RFC 3596: AAAA record type for IPv6 addresses.
      #
      # @param backend [Backends::Backend] DNS resolver backend
      # @param target [String] domain name to resolve
      # @param transport [Symbol] transport to assign to all candidates
      # @param port [Integer] port to assign to all candidates
      # @param source [Symbol, String] source tag for the candidate (e.g., :host_fallback)
      # @return [Array<Hash>] candidates with keys :transport, :host, :port, :source
      def host_candidates(backend, target, transport, port, source)
        addresses = []
        addresses += Array(backend.lookup_a(target))
        addresses += Array(backend.lookup_aaaa(target))
        addresses.uniq!

        addresses.collect { |address| candidate(transport, address, port, source) }
      end

      # Converts raw SRV DNS records into sorted candidate hashes.
      # Records are deterministically sorted by priority ascending then weight descending.
      # Records with an empty target or non-positive port are filtered out.
      #
      # RFC 2782 defines SRV record priority and weight fields and a weighted selection
      # algorithm; this implementation uses a deterministic ordering based on those fields.
      #
      # @param records [Array<Hash>, nil] raw SRV records with :priority, :weight, :target, :port keys
      # @param transport [Symbol] transport to assign
      # @param source [Symbol, String] source tag
      # @return [Array<Hash>] sorted, filtered candidate hashes
      def records_to_candidates(records, transport, source)
        Array(records).sort_by { |record| [record[:priority].to_i, -record[:weight].to_i] }.collect do |record|
          candidate(transport, record[:target].to_s, record[:port].to_i, source)
        end.reject { |entry| entry[:host].nil? || entry[:host].empty? || entry[:port] <= 0 }
      end

      # Builds a single candidate hash from its components.
      #
      # @param transport [Symbol, String] transport protocol
      # @param host [String] resolved IP address or hostname
      # @param port [Integer] port number
      # @param source [Symbol, String] resolution source tag (e.g., :srv, :naptr_srv, :host_fallback)
      # @return [Hash] candidate with keys :transport, :host, :port, :source
      def candidate(transport, host, port, source)
        {
          :transport => transport.to_s,
          :host => host,
          :port => port.to_i,
          :source => source.to_s
        }
      end

      # Returns the default port for the given transport.
      # Falls back to 5060 for unrecognized transports.
      #
      # RFC 3261 Section 18.1: default port for SIP is 5060 for UDP/TCP/SCTP.
      # RFC 3261 Section 26.2.2: default port for SIPS/TLS is 5061.
      #
      # @param transport [Symbol, String] transport symbol
      # @return [Integer] default port number
      def default_port(transport)
        DEFAULT_PORTS[transport.to_sym] || 5060
      end
    end
  end
end
