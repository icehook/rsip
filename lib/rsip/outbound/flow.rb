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

      # Returns a Hash of the flow's full state with String keys,
      # suitable for JSON serialization and Redis storage.
      #
      # @return [Hash<String, Object>]
      def to_h
        {
          "version"          => 1,
          "token"            => @token,
          "transport"        => @transport.to_s,
          "remote_host"      => @remote_host,
          "remote_port"      => @remote_port,
          "created_at"       => @created_at.to_i,
          "last_activity_at" => @last_activity_at.to_i,
          "failed"           => @failed,
          "failure_reason"   => @failure_reason
        }
      end

      private

      def generate_token
        "flow-#{SecureRandom.hex(16)}"
      end
    end
  end
end
