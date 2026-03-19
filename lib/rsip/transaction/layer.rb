# frozen_string_literal: true

module RSIP
  module Transaction
    # Registry that manages active SIP transactions (RFC 3261 Section 17).
    #
    # The layer stores transaction state machines keyed by a transaction ID
    # string derived from the Via branch parameter and the CSeq method.  It
    # creates new transactions for outgoing client requests and incoming server
    # requests, and matches incoming messages to existing transactions.
    #
    # The layer does *not* drive state machines; callers are responsible for
    # delivering messages and firing timers on the state machine objects
    # returned by {#create_client}, {#create_server}, {#match_client}, and
    # {#match_server}.
    #
    # Thread safety is out of scope — no Mutex is used.
    #
    # @example Creating and matching a client transaction
    #   layer = RSIP::Transaction::Layer.new
    #   sm    = layer.create_client(invite_request, transport: :udp)
    #   sm.initial_timers.each { |t| schedule(t) }
    #
    #   # when a response arrives:
    #   matching_sm = layer.match_client(response)
    #   matching_sm&.receive_response(response)
    class Layer
      # @return [Hash{String => Object}] active transactions keyed by ID
      attr_reader :transactions

      # Initialises an empty transaction registry.
      def initialize
        @transactions = {}
      end

      # Creates a new client transaction for an outgoing request.
      #
      # An {InviteClient} is created for INVITE requests; a {NonInviteClient}
      # is created for all other methods.
      #
      # @param request [RSIP::Message::SIPRequest] the outgoing SIP request
      # @param transport [Symbol] +:udp+ or +:tcp+
      # @return [InviteClient, NonInviteClient] the new state machine
      # @raise [RSIP::SIPError] if a transaction with the same ID already exists
      def create_client(request, transport: :udp)
        key = request.transaction_id
        raise RSIP::SIPError, "Transaction already exists: #{key}" if @transactions.key?(key)

        sm = if request.method == "INVITE"
               InviteClient.new(request, transport: transport)
             else
               NonInviteClient.new(request, transport: transport)
             end

        @transactions[key] = sm
        sm
      end

      # Creates a new server transaction for an incoming request.
      #
      # An {InviteServer} is created for INVITE requests; a {NonInviteServer}
      # is created for all other methods.
      #
      # @param request [RSIP::Message::SIPRequest] the incoming SIP request
      # @param transport [Symbol] +:udp+ or +:tcp+
      # @return [InviteServer, NonInviteServer] the new state machine
      # @raise [RSIP::SIPError] if a transaction with the same ID already exists
      def create_server(request, transport: :udp)
        key = request.transaction_id
        raise RSIP::SIPError, "Transaction already exists: #{key}" if @transactions.key?(key)

        sm = if request.method == "INVITE"
               InviteServer.new(request, transport: transport)
             else
               NonInviteServer.new(request, transport: transport)
             end

        @transactions[key] = sm
        sm
      end

      # Finds the client transaction matching an incoming response.
      #
      # The transaction ID is computed from the top Via branch and the CSeq
      # method in the response headers.  Returns +nil+ if no matching
      # transaction exists.
      #
      # @param response [RSIP::Message::SIPResponse] the incoming SIP response
      # @return [InviteClient, NonInviteClient, nil]
      def match_client(response)
        key = transaction_id_from_response(response)
        @transactions[key]
      end

      # Finds the server transaction matching an incoming request.
      #
      # Uses {RSIP::Message::SIPRequest#transaction_id} to compute the key.
      # Returns +nil+ if no matching transaction exists.
      #
      # @param request [RSIP::Message::SIPRequest] the incoming SIP request
      # @return [InviteServer, NonInviteServer, nil]
      def match_server(request)
        @transactions[request.transaction_id]
      end

      # Removes a transaction from the registry.
      #
      # No-op if the transaction ID is not present.
      #
      # @param transaction_id [String] the transaction ID to remove
      # @return [void]
      def remove(transaction_id)
        @transactions.delete(transaction_id)
        nil
      end

      # Returns the number of active transactions.
      #
      # @return [Integer]
      def active_count
        @transactions.size
      end

      # Returns all current transaction ID keys.
      #
      # @return [Array<String>]
      def transaction_ids
        @transactions.keys
      end

      private

      # Computes a transaction ID from a SIP response.
      #
      # Extracts the branch from the top Via header and the method from the
      # CSeq header, then forms "branch:method".  Returns +nil+ if either
      # header is missing or malformed.
      #
      # @param response [RSIP::Message::SIPResponse]
      # @return [String, nil]
      def transaction_id_from_response(response)
        via_header = response.headers_by_key("via").first
        cseq_header = response.headers_by_key("cseq").first
        return nil unless via_header && cseq_header

        branch_match = via_header.value.match(/branch\s*=\s*([^\s;,>]+)/i)
        return nil unless branch_match

        branch = branch_match[1]
        method = cseq_header.value.split.last
        return nil unless branch && method

        "#{branch}:#{method}"
      end
    end
  end
end
