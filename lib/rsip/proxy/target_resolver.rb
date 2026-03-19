module RSIP
  module Proxy
    # Determines the forwarding target set for a proxy request per RFC 3261 Section 16.5.
    # Target determination is pure logic -- no DNS, no network I/O.
    # Location service lookups are delegated to an injected callable.
    module TargetResolver
      extend self

      # Determines the forwarding target URIs for a request per RFC 3261 s.16.5.
      #
      # If the Request-URI has an maddr parameter, returns that maddr value as the
      # sole target (RFC 3261 s.16.5 step 2).
      #
      # If a location_service is provided and the Request-URI resolves to registered
      # contacts, returns those as the target set (RFC 3261 s.16.5 step 4).
      #
      # Otherwise returns the Request-URI itself as the sole target (RFC 3261 s.16.5
      # step 5 -- pass-through for loose routing and non-local destinations).
      #
      # @param request [RSIP::Message::SIPRequest] the incoming request to determine
      #   targets for
      # @param location_service [#call, nil] callable that accepts a URI string and
      #   returns an Array of target URI strings, or nil if not a local user.
      #   Example: ->(uri) { registrar.lookup(uri).map { |b| b[:contact] } }
      # @return [Array<String>] ordered list of target URI strings
      def determine_targets(request, location_service: nil)
        request_uri = request.request_uri

        maddr = request_uri.params["maddr"]
        return [maddr] if maddr

        if location_service
          contacts = location_service.call(request_uri.full)
          return contacts if contacts && !contacts.empty?
        end

        [request_uri.full]
      end
    end
  end
end
