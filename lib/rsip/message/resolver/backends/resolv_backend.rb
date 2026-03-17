module RSIP
  module Message
    module Resolver
      module Backends
        class ResolvBackend < Backend
          def initialize
            @resolver = Resolv::DNS.new
          end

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

          def lookup_a(name)
            @resolver.getresources(name, Resolv::DNS::Resource::IN::A).map { |record| record.address.to_s }
          rescue StandardError
            []
          end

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
