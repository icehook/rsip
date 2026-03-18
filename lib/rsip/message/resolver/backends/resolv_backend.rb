module RSIP
  module Message
    module Resolver
      module Backends
        # DNS resolver backend backed by Ruby's standard library `Resolv::DNS`.
        # Provides full support for NAPTR, SRV, A, and AAAA record types.
        # All lookup methods rescue `StandardError` and return empty arrays to
        # prevent DNS failures from propagating into the SIP parsing layer.
        #
        # RFC 3263 Section 4: resolver backends provide NAPTR, SRV, A, and AAAA lookups.
        # RFC 2782: SRV record format.
        # RFC 2915: NAPTR record format.
        # RFC 3596: AAAA record type for IPv6.
        class ResolvBackend < Backend
          # Initializes a new Resolv::DNS instance for all lookups.
          def initialize
            @resolver = Resolv::DNS.new
          end

          # Returns NAPTR records for the given domain.
          # Silently returns an empty array on DNS error.
          #
          # RFC 2915: NAPTR record fields: order, preference, service_name, replacement.
          # RFC 3263 Section 4.1: NAPTR records determine transport and SRV target.
          #
          # @param domain [String] domain name to query
          # @return [Array<Hash>] NAPTR records with :order, :preference, :service, :replacement keys
          def lookup_naptr(domain)
            records = []

            @resolver.getresources(domain, Resolv::DNS::Resource::IN::NAPTR).each do |record|
              records << {
                :order => record.order.to_i,
                :preference => record.preference.to_i,
                :service => record.service_name.to_s,
                :replacement => record.replacement.to_s
              }
            end

            records
          rescue StandardError
            []
          end

          # Returns SRV records for the given service name.
          # Silently returns an empty array on DNS error.
          #
          # RFC 2782: SRV record fields: priority, weight, port, target.
          # RFC 3263 Section 4.2: SRV records determine port and IP address.
          #
          # @param name [String] SRV name to query (e.g., "_sip._tcp.example.com")
          # @return [Array<Hash>] SRV records with :priority, :weight, :port, :target keys
          def lookup_srv(name)
            records = []

            @resolver.getresources(name, Resolv::DNS::Resource::IN::SRV).each do |record|
              records << {
                :priority => record.priority.to_i,
                :weight => record.weight.to_i,
                :port => record.port.to_i,
                :target => record.target.to_s
              }
            end

            records
          rescue StandardError
            []
          end

          # Returns IPv4 address strings from A records for the given hostname.
          # Silently returns an empty array on DNS error.
          #
          # RFC 1035: A records map hostnames to IPv4 addresses.
          #
          # @param name [String] hostname to resolve
          # @return [Array<String>] IPv4 address strings
          def lookup_a(name)
            @resolver.getresources(name, Resolv::DNS::Resource::IN::A).map { |record| record.address.to_s }
          rescue StandardError
            []
          end

          # Returns IPv6 address strings from AAAA records for the given hostname.
          # Silently returns an empty array on DNS error.
          #
          # RFC 3596: AAAA records map hostnames to IPv6 addresses.
          #
          # @param name [String] hostname to resolve
          # @return [Array<String>] IPv6 address strings
          def lookup_aaaa(name)
            @resolver.getresources(name, Resolv::DNS::Resource::IN::AAAA).map { |record| record.address.to_s }
          rescue StandardError
            []
          end
        end
      end
    end
  end
end
