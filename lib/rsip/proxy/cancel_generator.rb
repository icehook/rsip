module RSIP
  module Proxy
    # Generates CANCEL requests for pending proxy branches per RFC 3261 Section 16.10.
    #
    # When a 2xx or 6xx response is received on one branch, all other pending
    # branches must be cancelled. This module provides pure, stateless helpers
    # for generating those CANCEL requests.
    #
    # @see https://datatracker.ietf.org/doc/html/rfc3261#section-16.10 RFC 3261 Section 16.10
    # @see https://datatracker.ietf.org/doc/html/rfc3261#section-9 RFC 3261 Section 9
    module CancelGenerator
      extend self

      # Generates CANCEL requests for all pending branches in a response context.
      #
      # A pending branch is one that has been opened (request forwarded) but has not
      # yet received a final response. For each pending forwarded request, a CANCEL
      # is constructed using {RSIP::Message::CancelHelper#build_cancel}.
      #
      # @param response_context [ResponseContext] the proxy response tracking context;
      #   must respond to +#completed_branches+ returning an Array of branch strings
      # @param forwarded_requests [Array<SIPRequest>] all forwarded request copies,
      #   one per branch, with distinct top Via branch parameters
      # @return [Array<SIPRequest>] CANCEL requests for each pending branch
      def generate_cancels(response_context, forwarded_requests:)
        pending = forwarded_requests.reject do |req|
          branch = _extract_branch(req)
          response_context.completed_branches.include?(branch)
        end
        pending.map { |req| RSIP::Message::CancelHelper.build_cancel(req) }
      end

      private

      # Extracts the branch parameter from the top Via header of a request.
      #
      # Splits on comma before matching to handle comma-separated Via values.
      #
      # @param request [SIPRequest] the request whose top Via branch is needed
      # @return [String, nil] the branch value or nil if not present
      def _extract_branch(request)
        via = request.headers_by_key("via").first
        return unless via

        first_via = via.value.to_s.split(",").first.to_s
        m = first_via.match(/;branch=([^;,\s]+)/)
        m ? m[1] : nil
      end
    end
  end
end
