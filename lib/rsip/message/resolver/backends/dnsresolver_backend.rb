module RSIP
  module Message
    module Resolver
      # Namespace for DNS resolver backend implementations.
      # Each backend provides NAPTR, SRV, A, and AAAA lookup methods
      # as defined by {Backend}.
      #
      # RFC 3263 Section 4: resolver backends are interchangeable;
      # {DNSResolverBackend} is the default, {ResolvBackend} is available
      # via the :prefer_resolv_backend option.
      module Backends
        # DNS resolver backend backed by the optional `dnsresolver` gem.
        # Falls back to {ResolvBackend} for SRV and AAAA lookups because
        # dnsresolver does not natively support those record types.
        # Returns empty arrays gracefully when dnsresolver is not installed.
        #
        # RFC 3263 Section 4: NAPTR and A lookups are used by the resolver algorithm.
        # RFC 2782: SRV lookups are delegated to {ResolvBackend}.
        class DNSResolverBackend < Backend
          # @param options [Hash] options forwarded to DNSResolver::Resolver
          def initialize(options = {})
            @options = options || {}
          end

          # Returns NAPTR records for the given domain using the dnsresolver gem.
          # Silently returns an empty array when dnsresolver is unavailable or raises.
          #
          # RFC 2915: NAPTR record format.
          # RFC 3263 Section 4.1: NAPTR records are used to select transport and SRV target.
          #
          # @param domain [String] domain name to query
          # @return [Array<Hash>] NAPTR records with :order, :preference, :service, :replacement keys
          def lookup_naptr(domain)
            resolver = build_dnsresolver
            return [] unless resolver

            # dnsresolver currently returns replacement strings for NAPTR records.
            resolver.resolve(domain, :type => 'NAPTR').addresses.collect do |replacement|
              {
                :order => 0,
                :preference => 0,
                :service => nil,
                :replacement => replacement.to_s
              }
            end
          rescue StandardError
            []
          end

          # Returns IPv4 address strings from A records for the given name.
          # Silently returns an empty array on error.
          #
          # RFC 1035: A record maps hostname to IPv4 address.
          #
          # @param name [String] hostname to resolve
          # @return [Array<String>] IPv4 address strings
          def lookup_a(name)
            resolver = build_dnsresolver
            return [] unless resolver

            resolver.resolve(name, :type => 'A').addresses
          rescue StandardError
            []
          end

          # Returns SRV records by delegating to {ResolvBackend}.
          # RFC 2782: SRV record format.
          #
          # @param name [String] SRV name to query
          # @return [Array<Hash>] SRV records
          def lookup_srv(name)
            resolv_backend.lookup_srv(name)
          end

          # Returns AAAA records by delegating to {ResolvBackend}.
          # RFC 3596: AAAA record maps hostname to IPv6 address.
          #
          # @param name [String] hostname to resolve
          # @return [Array<String>] IPv6 address strings
          def lookup_aaaa(name)
            resolv_backend.lookup_aaaa(name)
          end

          private

          def build_dnsresolver
            require 'dnsresolver'
            DNSResolver::Resolver.new(@options)
          rescue LoadError
            nil
          end

          def resolv_backend
            @resolv_backend ||= RSIP::Message::Resolver::Backends::ResolvBackend.new
          end
        end
      end
    end
  end
end
