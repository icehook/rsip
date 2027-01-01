module RSIP
  module Proxy
    # Tracks proxy response state for a single stateful proxy transaction.
    # Aggregates responses from multiple forward branches per RFC 3261 Section 16.7.
    #
    # @example
    #   ctx = ResponseContext.new(original_invite)
    #   result = ctx.add_response(trying_response)
    #   result = ctx.add_response(final_response)
    #   ctx.best_final   # => the best final response to upstream
    class ResponseContext
      # @return [SIPRequest] the original forwarded request
      attr_reader :original_request

      # @return [Array<SIPResponse>] all responses received from branches
      attr_reader :responses

      # @return [Array<String>] Via branches that have produced a final response
      attr_reader :completed_branches

      # @param original_request [SIPRequest] the original forwarded request
      # @param target_count [Integer] number of branches opened (determines when all branches responded)
      def initialize(original_request, target_count: 1)
        @original_request = original_request
        @target_count = target_count
        @responses = []
        @completed_branches = []
        @two_xx_forwarded = false
        @seen_provisional_branches = []
      end

      # Adds a response from a branch.
      # Returns a symbol indicating what the proxy should do:
      # - :forward_immediately (2xx responses and first 1xx per branch)
      # - :absorb (retransmissions and non-first 1xx from a branch)
      # - :select_best (all branches have a final; proxy should forward best_final)
      #
      # @param response [SIPResponse] the response received
      # @param branch [String, nil] the Via branch this response arrived on (optional)
      # @return [Symbol] :forward_immediately | :absorb | :select_best
      def add_response(response, branch: nil)
        @responses << response
        code = response.status_code.to_i

        if code >= 200 && code < 300
          # RFC 3261 s.16.7: 2xx forwarded immediately; the branch that sent it
          # is final, so it must not be cancelled and must not be re-selected.
          @two_xx_forwarded = true
          mark_branch_completed(branch || branch_from(response))
          :forward_immediately
        elsif code >= 100 && code < 200
          # RFC 3261 s.16.7: forward first provisional per branch; absorb retransmissions.
          branch_key = branch || branch_from(response) || :untagged
          if @seen_provisional_branches.include?(branch_key)
            :absorb
          else
            @seen_provisional_branches << branch_key
            :forward_immediately
          end
        else
          # >= 300: final non-2xx; record branch and check if all are done.
          mark_branch_completed(branch || branch_from(response))
          all_branches_responded? ? :select_best : :absorb
        end
      end

      # Returns the best final response to forward upstream when all branches have responded.
      # Selection per RFC 3261 s.16.7 step 6:
      # - 6xx always wins
      # - otherwise: lowest class wins (2xx > 3xx > 4xx > 5xx ordering by preference)
      # - within same class: lower status code is preferred
      #
      # @return [SIPResponse, nil] best final response, or nil if no finals yet
      def best_final
        finals = final_responses
        return nil if finals.empty?

        # RFC 3261 s.16.7: 6xx global failure overrides all other responses.
        six_xx = finals.select { |r| r.status_code.to_i >= 600 && r.status_code.to_i < 700 }
        return six_xx.min_by { |r| r.status_code.to_i } unless six_xx.empty?

        # Prefer lowest class, then lowest code within that class.
        [200, 300, 400, 500].each do |floor|
          in_class = finals.select { |r| r.status_code.to_i >= floor && r.status_code.to_i < floor + 100 }
          return in_class.min_by { |r| r.status_code.to_i } unless in_class.empty?
        end

        finals.min_by { |r| r.status_code.to_i }
      end

      # Returns true if all branches have produced a final response.
      # @return [Boolean]
      def all_branches_responded?
        @completed_branches.size >= @target_count
      end

      # Extracts the branch parameter of the top Via header from a response.
      #
      # RFC 3261 Section 8.1.3.3: a proxy uses this branch to attribute the
      # response to the branch that sent the forwarded request.
      #
      # @param response [SIPResponse]
      # @return [String, nil] the branch, or nil when it cannot be determined
      def branch_from(response)
        response.headers_by_key("via").each do |header|
          top = RSIP::Message::Header.split_header_values(header.value).first.to_s
          match = top.match(/;branch\s*=\s*([^\s;,>]+)/i)
          return match[1] if match
        end
        nil
      end

      # Returns true if a 2xx has already been forwarded (forking complete).
      # @return [Boolean]
      def two_xx_forwarded?
        @two_xx_forwarded
      end

      private

      def final_responses
        @responses.select { |r| r.status_code.to_i >= 200 }
      end

      def mark_branch_completed(branch)
        if branch
          @completed_branches << branch unless @completed_branches.include?(branch)
        else
          @completed_branches << @completed_branches.size
        end
      end
    end
  end
end
