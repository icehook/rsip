module RSIP
  module Resolver
    # Implements RFC 3263 Section 4.2 and RFC 2782 SRV record resolution
    # with proper priority and weight ordering.
    #
    # SRV resolution per RFC 2782:
    #   - Query _sip._tcp.example.com, _sip._udp.example.com, etc. based on transport
    #   - Sort results by priority (lower is preferred)
    #   - Round-robin across equal-priority records by weight
    #   - Weighted selection algorithm per RFC 2782
    #
    # Usage:
    #   resolver = RSIP::Resolver::SRVResolver.new
    #   results  = resolver.resolve_srv("_sip._tcp", "example.com")
    #   # => [["sip1.example.com", 5060, 10, 20], ["sip2.example.com", 5060, 20, 10]]
    class SRVResolver
      # Initialize with an optional resolver backend (useful for testing).
      #
      # @param options [Hash] options
      #   :backend - a custom resolver backend implementing lookup_srv
      #   :prefer_resolv_backend - use Ruby stdlib Resolv instead of dnsresolver
      def initialize(options = {})
        @options = (options || {}).with_indifferent_access
      end

      # Resolve SRV records for the given service and domain, returning an
      # ordered array following RFC 2782 priority/weight rules.
      #
      # The full DNS name queried is "<service_name>.<domain>", for example
      # resolve_srv("_sip._tcp", "example.com") queries "_sip._tcp.example.com".
      #
      # RFC 2782: SRV record priority and weight ordering algorithm.
      # RFC 3263 Section 4.2: SRV query format for SIP server location.
      #
      # @param service_name [String] SRV service prefix, e.g. "_sip._tcp"
      # @param domain [String] the domain to query, e.g. "example.com"
      # @return [Array<Array>] sorted array of [host, port, priority, weight] tuples,
      #   ordered by priority ascending and then by RFC 2782 weighted selection
      #   within equal-priority groups. Returns an empty array when no records found.
      def resolve_srv(service_name, domain)
        return [] if service_name.nil? || service_name.to_s.strip.empty?
        return [] if domain.nil? || domain.to_s.strip.empty?

        srv_name = "#{service_name}.#{domain}"
        records = backend.lookup_srv(srv_name)
        return [] if records.nil? || records.empty?

        valid_records = records.select { |r| !r[:target].to_s.empty? && r[:port].to_i > 0 }
        return [] if valid_records.empty?

        sort_records(valid_records)
      end

      private

      def backend
        @backend ||= @options[:backend] || RSIP::Message::Resolver.default_backend(@options)
      end

      # Sort SRV records per RFC 2782:
      #   1. Group by priority ascending (lower value = higher preference)
      #   2. Within each priority group, apply RFC 2782 weighted random selection
      def sort_records(records)
        by_priority = records.group_by { |r| r[:priority].to_i }
        result = []

        by_priority.keys.sort.each do |priority|
          group = by_priority[priority].dup
          result.concat(weighted_shuffle(group))
        end

        result.collect do |record|
          [record[:target].to_s, record[:port].to_i, record[:priority].to_i, record[:weight].to_i]
        end
      end

      # Apply RFC 2782 weighted ordering to a group of equal-priority records.
      #
      # Algorithm per RFC 2782 Section 3:
      #   1. Place weight-0 records at the beginning of the list.
      #   2. Compute the sum of all weights and associate each record with a
      #      running sum in the chosen order.
      #   3. Pick a uniform random number in [0, sum] (inclusive per RFC 2782).
      #      The first record whose running sum >= the random number is selected.
      #   4. Remove the selected record and repeat for remaining records.
      def weighted_shuffle(records)
        ordered = []
        # RFC 2782 step 1: weight-0 records go first so they can be chosen
        # when the random pick is 0, giving them a small non-zero probability.
        remaining = records.sort_by { |r| r[:weight].to_i == 0 ? 0 : 1 }

        while remaining.any?
          total = remaining.sum { |r| r[:weight].to_i }

          if total.zero?
            ordered.concat(remaining)
            break
          end

          # RFC 2782: "Choose a uniform random number between 0 and the sum
          # computed (inclusive)".
          pick = rand(total + 1)
          running_sum = 0
          selected = nil

          remaining.each do |record|
            running_sum += record[:weight].to_i
            if running_sum >= pick
              selected = record
              break
            end
          end

          selected ||= remaining.last
          ordered << selected
          remaining = remaining.reject { |r| r.equal?(selected) }
        end

        ordered
      end
    end
  end
end
