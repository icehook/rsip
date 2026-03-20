module RSIP
  module Outbound
    class KeepAlive
      DEFAULT_INTERVAL_S = 25

      attr_reader :transport, :interval_s, :idle_threshold_s

      def initialize(options = {})
        options = (options || {}).with_indifferent_access
        @transport = (options[:transport] || :tcp).to_sym
        @interval_s = options[:interval_s] || DEFAULT_INTERVAL_S
        @idle_threshold_s = options[:idle_threshold_s] || 60
        @enabled = options.key?(:enabled) ? options[:enabled] : true
        @pending_transactions = 0
        @last_sent_at = options[:last_sent_at]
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
            :payload => "\r\n",
            :transport => @transport
          }
        ]
      end

      def safe_for_idle_timeout?
        @interval_s < @idle_threshold_s
      end
    end
  end
end
