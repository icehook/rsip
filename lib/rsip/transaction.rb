require_relative "transaction/timer"
require_relative "transaction/invite_server"
require_relative "transaction/non_invite_server"
require_relative "transaction/non_invite_client"
require_relative "transaction/invite_client"
require_relative "transaction/layer"

module RSIP
  # Namespace for SIP transaction state machines (RFC 3261 Section 17).
  #
  # Transaction state machines are pure (no built-in threading). Callers
  # receive {Timer} instances from state transitions and are responsible for
  # scheduling them.
  module Transaction
  end
end
