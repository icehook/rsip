module RSIP
  module Message
    module Resolver
      extend self

      DEFAULT_PORTS = {
        :udp => 5060,
        :tcp => 5060,
        :sctp => 5060,
        :tls => 5061
      }

      TRANSPORT_TO_SRV = {
        :udp => '_udp',
        :tcp => '_tcp',
        :sctp => '_sctp',
        :tls => '_tcp'
      }

      NAPTR_SERVICE_TO_TRANSPORT = {
        'SIP+D2U' => :udp,
        'SIP+D2T' => :tcp,
        'SIP+D2S' => :sctp,
        'SIPS+D2T' => :tls
      }

      def resolve(uri_or_string, options = {})
        options = (options || {}).with_indifferent_access
        uri = Parser.value_to_sip_uri(uri_or_string)
        return [] unless uri

        target = uri.params['maddr'] || uri.host
        return [] if target.nil? || target.empty?

        transport = requested_transport(uri, options)
        backend = options[:backend] || default_backend(options)

        if Resolv::AddressRegex =~ target
          return [candidate(transport, target, uri.port || default_port(transport), :numeric_target)]
        end

        if uri.port
          return host_candidates(backend, target, transport, uri.port.to_i, :explicit_port)
        end

        if transport
          return srv_or_host_candidates(backend, uri.schema, target, transport)
        end

        naptr_candidates = candidates_from_naptr(backend, uri, target, options)
        return naptr_candidates unless naptr_candidates.empty?

        fallback_transports(uri, options).each do |fallback_transport|
          candidates = srv_or_host_candidates(backend, uri.schema, target, fallback_transport)
          return candidates unless candidates.empty?
        end

        []
      end

      def default_backend(options = {})
        if options[:prefer_resolv_backend]
          return Backends::ResolvBackend.new
        end

        Backends::DNSResolverBackend.new
      end

      def requested_transport(uri, options = {})
        options = (options || {}).with_indifferent_access

        if uri.schema.to_s.downcase == 'sips'
          return :tls
        end

        requested = (uri.params['transport'] || options[:transport]).to_s.downcase
        return nil if requested.empty?

        requested.to_sym
      end

      def fallback_transports(uri, options = {})
        options = (options || {}).with_indifferent_access
        supported = options[:supported_transports] || %i[udp tcp tls sctp]

        if uri.schema.to_s.downcase == 'sips'
          %i[tls]
        else
          supported.collect { |t| t.to_sym }
        end
      end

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

      def srv_or_host_candidates(backend, schema, target, transport)
        service = schema.to_s.downcase == 'sips' || transport == :tls ? '_sips' : '_sip'
        proto = TRANSPORT_TO_SRV[transport] || '_udp'
        srv_name = "#{service}.#{proto}.#{target}"

        srv_candidates = records_to_candidates(backend.lookup_srv(srv_name), transport, :srv)
        return srv_candidates unless srv_candidates.empty?

        host_candidates(backend, target, transport, default_port(transport), :host_fallback)
      end

      def host_candidates(backend, target, transport, port, source)
        addresses = []
        addresses += Array(backend.lookup_a(target))
        addresses += Array(backend.lookup_aaaa(target))
        addresses.uniq!

        addresses.collect { |address| candidate(transport, address, port, source) }
      end

      def records_to_candidates(records, transport, source)
        Array(records).sort_by { |record| [record[:priority].to_i, -record[:weight].to_i] }.collect do |record|
          candidate(transport, record[:target].to_s, record[:port].to_i, source)
        end.reject { |entry| entry[:host].nil? || entry[:host].empty? || entry[:port] <= 0 }
      end

      def candidate(transport, host, port, source)
        {
          :transport => transport.to_s,
          :host => host,
          :port => port.to_i,
          :source => source.to_s
        }
      end

      def default_port(transport)
        DEFAULT_PORTS[transport.to_sym] || 5060
      end
    end
  end
end
