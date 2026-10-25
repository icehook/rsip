module RSIP
  # Optional entry point for the networking/user-agent tier.
  #
  # This file intentionally provides a clear compatibility gate before loading
  # any async/networking dependencies.
  #
  # Only Transport::WebSocket needs the async gems, via Async::WebSocket::Client.
  # The async-io gem is deliberately not required: it was folded into async 2.x,
  # and async-io 1.43 still expects the async/wrapper file that async 2.x removed,
  # so requiring it here made this whole entry point raise LoadError.
  if RUBY_VERSION < "3.3"
    raise LoadError,
      "RSIP agent tier requires Ruby >= 3.3. Core parsing/messaging remains available on Ruby >= 2.4 via require \"rsip\"."
  end

  begin
    require "async"
    require "async/websocket"
    require "rsip/transport"
    require "rsip/transport/manager"
    require "rsip/transport/udp"
    require "rsip/transport/tcp"
    require "rsip/transport/websocket"
    require "rsip/agent/configuration"
    require "rsip/agent/lifecycle"
    require "rsip/agent/event_loop"
    require "rsip/agent/messaging"
    require "rsip/agent/identity"
  rescue LoadError => e
    raise LoadError,
      "RSIP agent tier dependencies are missing. Install: async (~> 2.0), async-websocket (~> 0.26), io-event (~> 1.0). Original error: #{e.message}"
  end
end
