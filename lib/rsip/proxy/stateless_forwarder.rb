# frozen_string_literal: true

module RSIP
  module Proxy
    # Stateless proxy request-forwarding helpers per RFC 3261 Section 16.
    #
    # Implements the per-request processing steps a stateless proxy must perform
    # before forwarding a SIP request to the next hop (RFC 3261 s.16.4, 16.6).
    #
    # All methods treat their input as immutable and return new objects.
    #
    # @example Forward an INVITE through a proxy
    #   forwarded = RSIP::Proxy::StatelessForwarder.forward(
    #     request,
    #     next_hop_uri: "sip:nexthop.example.com",
    #     sent_by:      "proxy.example.com:5060"
    #   )
    #
    # @example Add a Record-Route before forwarding
    #   with_rr = RSIP::Proxy::StatelessForwarder.add_record_route(
    #     forwarded,
    #     proxy_uri: "sip:proxy.example.com;lr"
    #   )
    module StatelessForwarder
      extend self

      # Prepares a SIP request for stateless proxy forwarding per RFC 3261 s.16.6.
      #
      # Processing steps (RFC 3261 s.16.6):
      #   1. Decrement Max-Forwards (RFC 3261 s.16.4) — raises if 0 or missing.
      #   2. Replace the Max-Forwards header with the decremented value.
      #   3. Prepend the proxy's Via header (RFC 3261 s.16.6 step 8).
      #   4. Set the Request-URI to +next_hop_uri+ (RFC 3261 s.16.6 step 10).
      #
      # @param request [RSIP::Message::SIPRequest] the incoming request to forward
      # @param next_hop_uri [String, RSIP::Message::SIPURI] destination Request-URI
      # @param sent_by [String] proxy host:port used in the Via header, e.g. "proxy.example.com:5060"
      # @param transport [String] transport protocol: "UDP", "TCP", "TLS", or "SCTP" (default: "UDP")
      # @param branch [String, nil] Via branch parameter; auto-generated with the RFC 3261 magic
      #   cookie prefix ("z9hG4bK") when nil
      # @return [RSIP::Message::SIPRequest] new request ready to forward; original is never mutated
      # @raise [RSIP::SIPError] if Max-Forwards is 0 (RFC 3261 s.16.4: must not forward)
      # @raise [RSIP::SIPError] if the Max-Forwards header is absent
      def forward(request, next_hop_uri:, sent_by:, transport: "UDP", branch: nil)
        # RFC 3261 s.16.4: decrement Max-Forwards; raises SIPError if 0 or missing.
        new_mf = ViaHelper.decrement_max_forwards(request)

        # Replace the Max-Forwards header value in a new headers array.
        mf_header   = RSIP::Message::Header.parse_line("Max-Forwards: #{new_mf}")
        new_headers = request.headers.map do |h|
          h.is_a?(RSIP::Message::Header::MaxForwardsHeader) ? mf_header : h
        end

        # Build a temporary request carrying the updated headers (same URI for now).
        temp_req = RSIP::Message::SIPRequest.build(
          request.method,
          request.heading[:uri],
          "2.0",
          new_headers,
          request.body
        )

        # RFC 3261 s.16.6 step 8: prepend the proxy's Via header.
        via_req = ViaHelper.add_via(temp_req, sent_by: sent_by, transport: transport, branch: branch)

        # RFC 3261 s.16.6 step 10: replace the Request-URI with the next-hop URI.
        RSIP::Message::SIPRequest.build(
          via_req.method,
          next_hop_uri,
          "2.0",
          via_req.headers,
          via_req.body
        )
      end

      # Prepends a Record-Route header to a SIP request per RFC 3261 s.16.6.
      #
      # Proxies that wish to remain on the signalling path for subsequent
      # in-dialog requests MUST insert a Record-Route header containing their
      # own URI.  The URI MUST include the "lr" parameter for loose routing
      # per RFC 3261 s.16.6.
      #
      # @param request [RSIP::Message::SIPRequest] the request to modify
      # @param proxy_uri [String] the proxy's URI to record, MUST include ";lr",
      #   e.g. "sip:proxy.example.com;lr"
      # @return [RSIP::Message::SIPRequest] new request with Record-Route prepended;
      #   original is never mutated
      def add_record_route(request, proxy_uri:)
        rr_header  = RSIP::Message::Header.parse_line("Record-Route: <#{proxy_uri}>")
        new_headers = [rr_header] + request.headers

        RSIP::Message::SIPRequest.build(
          request.method,
          request.heading[:uri],
          "2.0",
          new_headers,
          request.body
        )
      end
    end
  end
end
