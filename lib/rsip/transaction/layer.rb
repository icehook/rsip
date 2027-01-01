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
      # Registry key prefix for transaction state machines built from requests
      # this element sends, matching responses coming back.
      # RFC 3261 Section 17: client and server transactions are separate
      # state machines even when they share a branch and method.
      CLIENT_KEY_PREFIX = "client:".freeze

      # Registry key prefix for transaction state machines built from requests
      # received from the network, matching retransmissions of those requests.
      SERVER_KEY_PREFIX = "server:".freeze

      # RFC 3261 Section 9.1: a CANCEL is a non-INVITE transaction of its own,
      # even though it shares the INVITE's branch and transaction ID.
      CANCEL_TRANSACTION_PREFIX = "CANCEL:".freeze

      # @return [Hash{String => Object}] active transactions keyed by side-prefixed ID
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
        key = transaction_id_from_request(request)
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
        key = server_key_from(request)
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
      # method in the response headers, then looked up among client
      # transactions only.  Returns +nil+ if no matching transaction exists.
      #
      # @param response [RSIP::Message::SIPResponse] the incoming SIP response
      # @return [InviteClient, NonInviteClient, nil]
      def match_client(response)
        key = transaction_id_from_response(response)
        key && @transactions["#{CLIENT_KEY_PREFIX}#{key}"]
      end

      # Finds the server transaction matching an incoming request.
      #
      # Uses {RSIP::Message::SIPRequest#transaction_id} to compute the key and
      # searches server transactions only. A CANCEL therefore never matches the
      # INVITE server transaction that shares its transaction ID.
      # Returns +nil+ if no matching transaction exists.
      #
      # @param request [RSIP::Message::SIPRequest] the incoming SIP request
      # @return [InviteServer, NonInviteServer, nil]
      def match_server(request)
        key = server_key_from(request)
        key && @transactions[key]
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

      # Computes the client registry key for an outgoing request.
      #
      # {RSIP::Message::SIPRequest#transaction_id} folds ACK and CANCEL under
      # the INVITE method so that they can reach the matching INVITE
      # transaction. CANCEL is itself a non-INVITE transaction, so its client
      # transaction is kept apart from the INVITE client transaction.
      #
      # @param request [RSIP::Message::SIPRequest]
      # @return [String]
      def transaction_id_from_request(request)
        branch = branch_from(request)
        return nil unless branch

        "#{CLIENT_KEY_PREFIX}#{cancel_key(branch, request.method) || transaction_key(branch, request.method)}"
      end

      # Returns the CANCEL client key for a message when its CSeq method is
      # CANCEL; +nil+ otherwise.
      #
      # CANCEL requests carry the INVITE branch but "CANCEL" in their CSeq, so
      # both requests and responses derive this key from the branch alone
      # (RFC 3261 Section 9.1: the CANCEL shares the INVITE branch).
      #
      # @param branch [String]
      # @param method [String, nil] the message method, when known
      # @return [String, nil] the CANCEL key, or nil when not a CANCEL
      def cancel_key(branch, method)
        return unless method.to_s.upcase == "CANCEL"

        "#{CANCEL_TRANSACTION_PREFIX}#{branch}:INVITE"
      end

      # RFC 3261 Section 17.2.3: transaction ID = branch + method, with ACK,
      # CANCEL, and INVITE folded under the INVITE method.
      #
      # @param branch [String]
      # @param method [String, nil]
      # @return [String]
      def transaction_key(branch, method)
        method = method.to_s.upcase
        txn_method = %w[INVITE ACK CANCEL].include?(method) ? "INVITE" : method
        "#{branch}:#{txn_method}"
      end

      # Computes the server registry key for an incoming request.
      #
      # ACK is sent by the UAC and never carries a server transaction, so it
      # keeps matching the INVITE server transaction (RFC 3261 Section 17.2.3).
      # CANCEL is its own non-INVITE transaction even though it reuses the
      # INVITE branch (RFC 3261 Section 9.1), so it gets its own key.
      #
      # @param request [RSIP::Message::SIPRequest]
      # @return [String, nil]
      def server_key_from(request)
        key = request.transaction_id
        return unless key

        cancel = cancel_key(branch_from(request), request.method)
        "#{SERVER_KEY_PREFIX}#{cancel || key}"
      end

      # Extracts the branch parameter from the top Via header of a request.
      #
      # @param request [RSIP::Message::SIPRequest]
      # @return [String, nil]
      def branch_from(request)
        via = request.headers_by_key("via").first
        branch_from_via(via) if via
      end

      # Extracts the branch parameter from the first Via value of a header.
      #
      # @param header [RSIP::Message::GenericHeader, nil]
      # @return [String, nil]
      def branch_from_via(header)
        top = Message::Header.split_header_values(header.value).first.to_s
        match = top.match(/;branch\s*=\s*([^\s;,>]+)/i)
        match && match[1]
      end

      # Builds a registry key for one side of a transaction.
      #
      # @param prefix [String] {CLIENT_KEY_PREFIX} or {SERVER_KEY_PREFIX}
      # @param transaction_id [String]
      # @return [String]
      def registry_key(prefix, transaction_id)
        "#{prefix}#{transaction_id}"
      end

      # Computes a transaction ID from a SIP response.
      #
      # Extracts the branch from the top Via header and the method from the
      # CSeq header, then forms "branch:method". A CANCEL response is kept apart
      # from the INVITE response that shares its transaction ID.
      # Returns +nil+ if either header is missing or malformed.
      #
      # @param response [RSIP::Message::SIPResponse]
      # @return [String, nil]
      def transaction_id_from_response(response)
        via_header = response.headers_by_key("via").first
        cseq_header = response.headers_by_key("cseq").first
        return nil unless via_header && cseq_header

        branch = branch_from_via(via_header)
        method = cseq_header.value.split.last
        return nil unless branch && method

        cancel_key(branch, method) || transaction_key(branch, method)
      end
    end
  end
end
