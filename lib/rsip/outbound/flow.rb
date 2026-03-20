require "securerandom"

module RSIP
  module Outbound
    class Flow
      attr_reader :token, :transport, :remote_host, :remote_port
      attr_reader :created_at, :last_activity_at, :failure_reason

      def initialize(options = {})
        options = (options || {}).with_indifferent_access
        now = options[:now] || Time.now

        @token = options[:token] || generate_token
        @transport = options[:transport].to_sym
        @remote_host = options[:remote_host]
        @remote_port = options[:remote_port].to_i
        @created_at = now
        @last_activity_at = now
        @failed = false
        @failure_reason = nil
      end

      def touch!(now = nil)
        @last_activity_at = now || Time.now
      end

      def mark_failed!(reason = nil)
        @failed = true
        @failure_reason = reason
      end

      def failed?
        @failed == true
      end

      def active?
        !failed?
      end

      private

      def generate_token
        "flow-#{SecureRandom.hex(16)}"
      end
    end
  end
end
