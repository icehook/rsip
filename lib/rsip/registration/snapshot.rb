module RSIP
  module Registration
    # Version and migration rules for persisted registration client state.
    module Snapshot
      extend self # rubocop:disable Style/ModuleFunction -- RSIP namespace convention

      VERSION = 2
      SUPPORTED_VERSIONS = [1, VERSION].freeze

      # RFC 3261 Section 10: restore only known registration states and obtain
      # credentials from the embedding application rather than persisted state.
      def state(hash, password:, states:)
        version = hash["version"]
        unless SUPPORTED_VERSIONS.include?(version)
          raise ArgumentError, "unsupported registration snapshot version: #{version.inspect}"
        end
        if version == 1 && !hash["password"].nil? && password.nil?
          raise ArgumentError, "version 1 snapshot carries a password; pass an explicit password: to migrate it"
        end

        value = hash["state"]
        state = value.to_s.to_sym
        return state if states.include?(state)

        raise ArgumentError, "unknown registration state: #{value.inspect}"
      end
    end
  end
end
