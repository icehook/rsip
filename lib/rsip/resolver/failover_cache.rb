module RSIP
  module Resolver
    # Implements RFC 3263 Section 5 backup server selection and failure caching.
    #
    # Per RFC 3263 Section 5:
    #   - When a server fails (connection error, timeout, 5xx response), it is
    #     marked as unavailable and excluded from selection for the TTL period.
    #   - After a successful transaction the server is restored to available.
    #   - On failure, the next server from the SRV-ordered list is selected.
    #
    # Usage:
    #   cache = RSIP::Resolver::FailoverCache.new
    #   cache.mark_failure("sip1.example.com:5060", "timeout")
    #   cache.available?("sip1.example.com:5060")  # => false (within TTL)
    #   cache.get_next_server([["sip1.example.com", 5060], ["sip2.example.com", 5060]])
    #   # => ["sip2.example.com", 5060]
    #   cache.mark_success("sip1.example.com:5060")
    #   cache.available?("sip1.example.com:5060")  # => true
    class FailoverCache
      # Default TTL in seconds for which a failed server is excluded from selection.
      # RFC 3263 Section 5: implementations should cache failure information
      # for a reasonable period to avoid repeatedly trying known-bad servers.
      DEFAULT_TTL = 30

      # @param options [Hash]
      #   :ttl   - seconds a failed server is excluded (default: 30); must be a positive integer
      #   :clock - callable returning current time; injectable for testing
      def initialize(options = {})
        opts = options.with_indifferent_access
        @ttl   = (opts[:ttl] || DEFAULT_TTL).to_i
        @clock = opts[:clock] || method(:default_clock)
        @failures = {}
      end

      # Record a failure for the given server.
      #
      # @param server_id [String] identifier for the server, e.g. "host:port"
      # @param reason    [String, nil] human-readable failure reason (stored for diagnostics)
      def mark_failure(server_id, reason = nil)
        @failures[server_id.to_s] = { :failed_at => current_time, :reason => reason }
      end

      # Remove a server from the failure cache, restoring it to available.
      #
      # @param server_id [String] identifier for the server
      def mark_success(server_id)
        @failures.delete(server_id.to_s)
      end

      # Check whether a server is currently considered available.
      #
      # A server is available when it has no recorded failure, or when its
      # failure record has expired (i.e., failed_at + ttl <= now).
      #
      # @param server_id [String] identifier for the server
      # @return [Boolean]
      def available?(server_id)
        entry = @failures[server_id.to_s]
        return true if entry.nil?

        current_time - entry[:failed_at] >= @ttl
      end

      # Return the first available server from the ordered SRV server list.
      #
      # Each element of +servers_from_dns+ may be:
      #   - An Array  [host, port, ...]  (the format returned by SRVResolver)
      #   - A Hash    { :host => host, :port => port, ... }
      #
      # The server_id used for availability checks is "host:port".
      #
      # @param servers_from_dns [Array] ordered list of server tuples or hashes
      # @return [Array, Hash, nil] the first available server entry, or nil when all are unavailable
      def get_next_server(servers_from_dns)
        return nil if servers_from_dns.nil? || servers_from_dns.empty?

        servers_from_dns.each do |server|
          id = server_id_for(server)
          return server if available?(id)
        end

        nil
      end

      private

      def current_time
        @clock.call
      end

      def default_clock
        Time.now
      end

      # Derive a "host:port" string from either an Array or Hash server entry.
      def server_id_for(server)
        if server.is_a?(Array)
          "#{server[0]}:#{server[1]}"
        else
          "#{server[:host]}:#{server[:port]}"
        end
      end
    end
  end
end
