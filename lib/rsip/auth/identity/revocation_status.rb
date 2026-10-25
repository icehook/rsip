# frozen_string_literal: true

module RSIP
  module Auth
    module Identity
      # Immutable revocation status for a certificate leaf/issuer pair.
      #
      # @attr_reader status [Symbol] :good, :revoked, or :unknown
      # @attr_reader checked_at [Integer, nil] epoch seconds when status was determined
      # @attr_reader next_update [Integer, nil] epoch seconds after which status is stale
      # @attr_reader source [Symbol] :ocsp, :crl, :caller, or :none
      # @attr_reader reason [String, nil] revocation reason when status is :revoked
      class RevocationStatus
        attr_reader :status, :checked_at, :next_update, :source, :reason

        # @param status [Symbol] :good, :revoked, :unknown
        # @param checked_at [Integer, nil] epoch seconds
        # @param next_update [Integer, nil] epoch seconds
        # @param source [Symbol] :ocsp, :crl, :caller, :none
        # @param reason [String, nil] revocation reason
        def initialize(status:, checked_at: nil, next_update: nil,
                       source: :none, reason: nil)
          unless %i[good revoked unknown].include?(status.to_sym)
            raise ArgumentError, "Invalid revocation status: #{status}"
          end

          @status = status.to_sym
          @checked_at = checked_at&.to_i
          @next_update = next_update&.to_i
          @source = source.to_sym
          @reason = reason ? reason.to_s.dup.freeze : nil
          freeze
        end

        # @return [Boolean] true when the status is :good
        def good?
          @status == :good
        end

        # @return [Boolean] true when the status is :revoked
        def revoked?
          @status == :revoked
        end

        # @return [Boolean] true when the status is :unknown
        def unknown?
          @status == :unknown
        end

        # Returns a plain hash representation.
        # @return [Hash{String => Object}]
        def to_h
          {
            "status" => @status.to_s,
            "checked_at" => @checked_at,
            "next_update" => @next_update,
            "source" => @source.to_s,
            "reason" => @reason
          }
        end
      end
    end
  end
end
