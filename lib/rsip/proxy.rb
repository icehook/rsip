# frozen_string_literal: true

# RFC 3261 Section 16: Proxy Behavior
#
# Top-level namespace for stateless and stateful SIP proxy helpers.
# Each sub-module addresses a specific aspect of proxy processing as
# defined in RFC 3261 Sections 16.4 through 16.11.
module RSIP
  module Proxy
  end
end

require_relative "proxy/via_helper"
require_relative "proxy/stateless_forwarder"
require_relative "proxy/response_context"
require_relative "proxy/target_resolver"
require_relative "proxy/cancel_generator"
