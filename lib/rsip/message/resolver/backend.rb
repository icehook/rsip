module RSIP
  module Message
    module Resolver
      # Abstract base class for DNS resolver backends used by {RSIP::Message::Resolver}.
      #
      # Subclasses implement the four lookup methods to provide DNS resolution
      # results in a uniform format. The default implementations return empty arrays,
      # making this class safe to use as a no-op stub in tests.
      #
      # RFC 3263 Section 4: resolver backends provide NAPTR, SRV, A, and AAAA lookups.
      # RFC 2782: SRV record format.
      # RFC 2915: NAPTR record format.
      class Backend
        # Returns NAPTR records for the given domain.
        # RFC 2915: NAPTR records contain order, preference, service, and replacement fields.
        #
        # @param _domain [String] domain name to query
        # @return [Array<Hash>] NAPTR records; empty by default
        def lookup_naptr(_domain)
          []
        end

        # Returns SRV records for the given service name.
        # RFC 2782: SRV records contain priority, weight, port, and target fields.
        #
        # @param _name [String] SRV name to query (e.g., "_sip._tcp.example.com")
        # @return [Array<Hash>] SRV records; empty by default
        def lookup_srv(_name)
          []
        end

        # Returns IPv4 address strings from A records for the given name.
        # RFC 1035: A records map hostnames to IPv4 addresses.
        #
        # @param _name [String] hostname to resolve
        # @return [Array<String>] IPv4 address strings; empty by default
        def lookup_a(_name)
          []
        end

        # Returns IPv6 address strings from AAAA records for the given name.
        # RFC 3596: AAAA records map hostnames to IPv6 addresses.
        #
        # @param _name [String] hostname to resolve
        # @return [Array<String>] IPv6 address strings; empty by default
        def lookup_aaaa(_name)
          []
        end
      end
    end
  end
end
