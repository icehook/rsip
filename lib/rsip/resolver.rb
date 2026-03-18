require "rsip/resolver/transport_selector"
require "rsip/resolver/srv_resolver"
require "rsip/resolver/failover_cache"

module RSIP
  # Namespace for RFC 3263 DNS-based SIP server location utilities.
  #
  # Contains higher-level resolver helpers built on top of {RSIP::Message::Resolver}:
  # - {Resolver::TransportSelector} - selects transport and candidate servers for a URI
  # - {Resolver::SRVResolver} - resolves SRV records with RFC 2782 priority/weight ordering
  # - {Resolver::FailoverCache} - tracks failed servers per RFC 3263 Section 5
  #
  # RFC 3263: Locating SIP servers.
  # RFC 2782: DNS SRV records.
  module Resolver
  end
end
