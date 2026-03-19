# frozen_string_literal: true

require "securerandom"

module RSIP
  module Proxy
    # Via header processing helpers for SIP proxy behavior.
    #
    # Implements the Via-related steps of RFC 3261 proxy processing:
    #
    # - {.add_via}              — RFC 3261 s.16.6 step 8: insert a Via header when forwarding a request.
    # - {.remove_top_via}       — RFC 3261 s.16.7 step 4: remove the top Via when forwarding a response.
    # - {.validate_top_via}     — RFC 3261 s.16.11: confirm a response is addressed to this proxy.
    # - {.decrement_max_forwards} — RFC 3261 s.16.4: enforce the hop-count limit.
    #
    # All methods treat their input as immutable and return new objects.
    #
    # @example Forward an INVITE through a proxy
    #   new_req = RSIP::Proxy::ViaHelper.add_via(request, sent_by: "proxy.example.com:5060")
    #   hops_left = RSIP::Proxy::ViaHelper.decrement_max_forwards(request)
    module ViaHelper
      extend self

      # Prepends a Via header to a SIP request on behalf of a forwarding proxy.
      #
      # RFC 3261 s.16.6 step 8 requires the proxy to insert a Via header field value
      # before forwarding. The branch parameter MUST start with the magic cookie
      # "z9hG4bK" (RFC 3261 s.8.1.1.7).
      #
      # @param request [RSIP::Message::SIPRequest] the request to modify
      # @param sent_by [String] proxy host:port, e.g. "proxy.example.com:5060"
      # @param transport [String] transport protocol: "UDP", "TCP", "TLS", or "SCTP"
      # @param branch [String, nil] branch parameter value; auto-generated with the
      #   RFC 3261 magic cookie prefix when nil
      # @return [RSIP::Message::SIPRequest] new request with the Via prepended; the
      #   original request is never mutated
      def add_via(request, sent_by:, transport: "UDP", branch: nil)
        # RFC 3261 s.8.1.1.7: the branch MUST begin with the magic cookie "z9hG4bK".
        branch ||= "z9hG4bK#{SecureRandom.hex(8)}"

        via_line = "Via: SIP/2.0/#{transport} #{sent_by};branch=#{branch}"
        new_via  = RSIP::Message::Header.parse_line(via_line)

        new_headers = [new_via] + request.headers

        RSIP::Message::SIPRequest.build(
          request.method,
          request.heading[:uri],
          "2.0",
          new_headers,
          request.body
        )
      end

      # Strips the top Via header from a SIP response before forwarding upstream.
      #
      # RFC 3261 s.16.7 step 4: the proxy MUST remove the top Via header field
      # value before forwarding the response to the previous hop.
      #
      # @param response [RSIP::Message::SIPResponse] the response to modify
      # @return [RSIP::Message::SIPResponse] new response with the top Via removed;
      #   the original response is never mutated
      def remove_top_via(response)
        via_removed = false
        new_headers = response.headers.reject do |h|
          if !via_removed && h.is_a?(RSIP::Message::Header::ViaHeader)
            via_removed = true
            true
          else
            false
          end
        end

        new_resp = RSIP::Message::SIPResponse.build(
          response.version || "2.0",
          response.status_code,
          new_headers,
          reason: response.reason
        )

        # Preserve the original body (RFC 3261 s.16.7: proxy MUST NOT modify body).
        if (body_content = response.body) && !body_content.empty?
          new_resp.data = new_resp.data + body_content
        end

        new_resp
      end

      # Checks that the top Via header's sent-by matches the expected value.
      #
      # RFC 3261 s.16.11: the proxy MUST inspect the top Via to verify that the
      # response is intended for it before stripping and forwarding upstream.
      # Host comparison is case-insensitive; port comparison is exact.
      #
      # @param response [RSIP::Message::SIPResponse] the response to inspect
      # @param expected_sent_by [String] expected sent-by string, e.g. "proxy.example.com:5060"
      # @return [Boolean] true if the top Via sent-by matches; false if there is no
      #   Via header or the sent-by does not match
      def validate_top_via(response, expected_sent_by)
        via_headers = response.headers_by_key("via")
        return false if via_headers.nil? || via_headers.empty?

        parsed = via_headers.first.parsed_value
        return false unless parsed && parsed.object.is_a?(Hash)

        obj  = parsed.object
        host = obj["host"].to_s
        port = obj["port"]

        # RFC 3261 s.20.42: sent-by = host [ COLON port ]
        actual_sent_by = port ? "#{host}:#{port}" : host

        # Host is case-insensitive (RFC 3261 s.19.1.4); port is numeric — downcasing both
        # strings achieves the required semantics in a single comparison.
        actual_sent_by.downcase == expected_sent_by.downcase
      end

      # Returns the decremented Max-Forwards value for a request to be forwarded.
      #
      # RFC 3261 s.16.4: a proxy MUST NOT forward a request when Max-Forwards reaches
      # zero, and MUST decrement by 1 before forwarding otherwise.
      # This method does not return a new request; the caller uses the returned integer
      # when constructing the forwarded request's Max-Forwards header.
      #
      # @param request [RSIP::Message::SIPRequest] the request to inspect
      # @return [Integer] the decremented Max-Forwards value (current - 1)
      # @raise [RSIP::SIPError] if the Max-Forwards header is absent
      # @raise [RSIP::SIPError] if Max-Forwards is already 0 (must not forward)
      def decrement_max_forwards(request)
        mf_headers = request.headers_by_key("max-forwards")
        raise RSIP::SIPError, "Max-Forwards header missing" if mf_headers.empty?

        current = mf_headers.first.parsed_value.object.to_i

        # RFC 3261 s.16.4: if the value is 0 the proxy MUST NOT forward the request.
        if current == 0
          raise RSIP::SIPError,
                "Max-Forwards is 0; request must not be forwarded (RFC 3261 s.16.4)"
        end

        current - 1
      end
    end
  end
end
