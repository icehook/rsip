module RSIP
  module Message
    module Resolver
      module Backends
        class DNSResolverBackend < Backend
          def initialize(options = {})
            @options = options || {}
          end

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

          def lookup_a(name)
            resolver = build_dnsresolver
            return [] unless resolver

            resolver.resolve(name, :type => 'A').addresses
          rescue StandardError
            []
          end

          def lookup_srv(name)
            resolv_backend.lookup_srv(name)
          end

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
