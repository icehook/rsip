module RSIP
  module Outbound
    class KeepAlive
      DEFAULT_INTERVAL_S = 25

      # RFC 5626 Section 3.5.1: double-CRLF = CR LF CR LF.
      DOUBLE_CRLF = "\r\n\r\n"

      attr_reader :transport, :interval_s, :idle_threshold_s, :pending_transactions

      def initialize(options = {})
        options = (options || {}).with_indifferent_access
        @transport = (options[:transport] || :tcp).to_sym
        @interval_s = options[:interval_s] || DEFAULT_INTERVAL_S
        @idle_threshold_s = options[:idle_threshold_s] || 60
        @enabled = options.key?(:enabled) ? options[:enabled] : true
        @pending_transactions = options[:pending_transactions] || 0
        @last_sent_at = options[:last_sent_at]
        @last_sent_at = Time.at(@last_sent_at) if @last_sent_at.is_a?(Numeric)
      end

      def enabled?
        return false if @transport == :udp

        @enabled == true
      end

      def transaction_started
        @pending_transactions += 1
      end

      def transaction_finished
        @pending_transactions -= 1 if @pending_transactions > 0
      end

      def tick(now = Time.now)
        return [] unless enabled?
        return [] if @pending_transactions > 0

        if @last_sent_at.nil?
          @last_sent_at = now
          return []
        end

        elapsed = now - @last_sent_at
        return [] if elapsed < @interval_s

        @last_sent_at = now
        [
          {
            :type => :send_keep_alive,
            # RFC 5626 Section 3.5.1: the client ping is a double-CRLF sequence.
            :payload => DOUBLE_CRLF,
            :transport => @transport
          }
        ]
      end

      def safe_for_idle_timeout?
        @interval_s < @idle_threshold_s
      end

      # Returns a Hash of the keep-alive state with String keys,
      # suitable for JSON serialization and Redis storage.
      #
      # @return [Hash<String, Object>]
      def to_h
        {
          "version"              => 1,
          "transport"            => @transport.to_s,
          "interval_s"           => @interval_s,
          "idle_threshold_s"     => @idle_threshold_s,
          "enabled"              => @enabled,
          "pending_transactions" => @pending_transactions,
          "last_sent_at"         => @last_sent_at&.to_i
        }
      end
    end
  end
end
