module RSIP
  module Message
    # Helpers for RFC 6665 (SIP-Specific Event Notification).
    #
    # RFC 6665 defines the SUBSCRIBE and NOTIFY framework used by SIP event
    # packages. SUBSCRIBE requests establish, refresh, or terminate a
    # subscription, while NOTIFY requests report state changes for the
    # subscribed event package.
    #
    # This module provides:
    # - {.build_subscribe}     -- constructs a SUBSCRIBE request
    # - {.build_notify}        -- constructs a NOTIFY request
    # - {.subscribe?}          -- tests whether a request is SUBSCRIBE
    # - {.notify?}             -- tests whether a request is NOTIFY
    # - {.subscription_state}  -- extracts the subscription state token
    # - {.event_type}          -- extracts the event package token
    #
    # @see https://datatracker.ietf.org/doc/html/rfc6665 RFC 6665
    module SubscribeNotifyHelper
      extend self

      SUBSCRIBE_METHOD = "SUBSCRIBE".freeze
      NOTIFY_METHOD = "NOTIFY".freeze
      DEFAULT_MAX_FORWARDS = 70
      DEFAULT_EXPIRES = 3600
      DEFAULT_NOTIFY_CONTENT_TYPE = "text/plain".freeze
      SUPPORTED_HEADER = "supported".freeze
      EVENTLIST_OPTION_TAG = "eventlist".freeze

      # Builds a SUBSCRIBE request for a target event package.
      #
      # RFC 6665 Section 4.4.1: a SUBSCRIBE request identifies the event package
      # in the Event header and uses Expires to create, refresh, or terminate the
      # subscription.
      #
      # @param target_uri [String, SIPURI] the SIP URI to send the SUBSCRIBE to
      # @param event [String] Event header value for the event package
      # @param from [String] From header value
      # @param to [String] To header value
      # @param call_id [String] Call-ID value
      # @param cseq [Integer] CSeq sequence number
      # @param expires [Integer] requested subscription duration in seconds
      # @param via [String, nil] optional Via header value (without "Via: " prefix)
      # @param max_forwards [Integer] Max-Forwards value
      # @param additional_headers [Array<RSIP::Message::Header::GenericHeader>] extra headers
      # @return [RSIP::Message::SIPRequest]
      # @see RSIP::Message::SIPRequest.build
      def build_subscribe(target_uri, event:, from:, to:, call_id:, cseq:, expires: DEFAULT_EXPIRES,
                          via: nil, max_forwards: DEFAULT_MAX_FORWARDS, additional_headers: [])
        headers = base_request_headers(from, to, call_id, cseq, SUBSCRIBE_METHOD, via, max_forwards)
        headers << Header.parse_line("Event: #{event}")
        headers << Header.parse_line("Expires: #{expires}")
        headers << contact_header(from, additional_headers)
        headers << supported_header(additional_headers)
        headers << Header.parse_line("Content-Length: 0")
        append_additional_headers(headers, additional_headers)
        headers.compact!

        SIPRequest.build(SUBSCRIBE_METHOD, target_uri, "2.0", headers, "")
      end

      # Builds a NOTIFY request for an active subscription.
      #
      # RFC 6665 Section 6: a NOTIFY request carries the Event header identifying
      # the subscription package and the Subscription-State header describing the
      # current subscription state.
      #
      # @param target_uri [String, SIPURI] the SIP URI to send the NOTIFY to
      # @param event [String] Event header value for the event package
      # @param subscription_state [String] Subscription-State header value
      # @param from [String] From header value
      # @param to [String] To header value
      # @param call_id [String] Call-ID value
      # @param cseq [Integer] CSeq sequence number
      # @param body [String] NOTIFY body payload
      # @param content_type [String, nil] Content-Type value for non-empty bodies
      # @param via [String, nil] optional Via header value (without "Via: " prefix)
      # @param max_forwards [Integer] Max-Forwards value
      # @param additional_headers [Array<RSIP::Message::Header::GenericHeader>] extra headers
      # @return [RSIP::Message::SIPRequest]
      # @see RSIP::Message::SIPRequest.build
      def build_notify(target_uri, event:, subscription_state:, from:, to:, call_id:, cseq:, body: "",
                       content_type: nil, via: nil, max_forwards: DEFAULT_MAX_FORWARDS, additional_headers: [])
        payload = body.to_s
        headers = base_request_headers(from, to, call_id, cseq, NOTIFY_METHOD, via, max_forwards)
        headers << Header.parse_line("Event: #{event}")
        headers << Header.parse_line("Subscription-State: #{subscription_state}")

        if payload.empty?
          headers << Header.parse_line("Content-Length: 0")
        else
          headers << Header.parse_line("Content-Type: #{content_type || DEFAULT_NOTIFY_CONTENT_TYPE}")
          headers << Header.parse_line("Content-Length: #{payload.bytesize}")
        end

        append_additional_headers(headers, additional_headers)
        headers.compact!

        SIPRequest.build(NOTIFY_METHOD, target_uri, "2.0", headers, payload)
      end

      # Returns true when +request+ is a SUBSCRIBE request.
      #
      # RFC 6665 Section 4 defines SUBSCRIBE as the request method used to create,
      # refresh, and terminate event subscriptions.
      #
      # @param request [RSIP::Message::SIPRequest] candidate request
      # @return [Boolean]
      def subscribe?(request)
        request_method?(request, SUBSCRIBE_METHOD)
      end

      # Returns true when +request+ is a NOTIFY request.
      #
      # RFC 6665 Section 6 defines NOTIFY as the request method used to report
      # subscription state and event state changes.
      #
      # @param request [RSIP::Message::SIPRequest] candidate request
      # @return [Boolean]
      def notify?(request)
        request_method?(request, NOTIFY_METHOD)
      end

      # Extracts the leading subscription state token from a NOTIFY request.
      #
      # RFC 6665 Section 4.1.3: the Subscription-State header begins with a state
      # token such as "active", "pending", or "terminated", optionally followed
      # by semicolon-separated parameters.
      #
      # @param notify_request [RSIP::Message::SIPRequest] NOTIFY request to inspect
      # @return [String, nil] leading subscription state token, or nil if absent
      def subscription_state(notify_request)
        header_token(notify_request, "subscription-state")
      end

      # Extracts the leading event package token from a SIP request.
      #
      # RFC 6665 Section 4.4.1 and Section 6: the Event header begins with the
      # event package token and may include semicolon-separated parameters.
      #
      # @param request [RSIP::Message::SIPRequest] request to inspect
      # @return [String, nil] leading event package token, or nil if absent
      def event_type(request)
        header_token(request, "event")
      end

      private

      # Builds the standard request headers shared by SUBSCRIBE and NOTIFY.
      #
      # @param from [String] From header value
      # @param to [String] To header value
      # @param call_id [String] Call-ID value
      # @param cseq [Integer] CSeq sequence number
      # @param method [String] SIP method token
      # @param via [String, nil] Via header value
      # @param max_forwards [Integer] Max-Forwards value
      # @return [Array<RSIP::Message::Header::GenericHeader>]
      def base_request_headers(from, to, call_id, cseq, method, via, max_forwards)
        headers = []
        headers << Header.parse_line("From: #{from}")
        headers << Header.parse_line("To: #{to}")
        headers << Header.parse_line("Call-ID: #{call_id}")
        headers << Header.parse_line("CSeq: #{cseq} #{method}")
        headers << Header.parse_line("Max-Forwards: #{max_forwards}")
        headers << Header.parse_line("Via: #{via}") if via
        headers
      end

      # Builds a Contact header from the From address-of-record when available.
      #
      # @param from [String] From header value
      # @param additional_headers [Array<RSIP::Message::Header::GenericHeader>] extra headers
      # @return [RSIP::Message::Header::GenericHeader, nil]
      def contact_header(from, additional_headers)
        return nil if header_present?(additional_headers, "contact")

        uri = Parser.parse_uri_from_address_of_record(from)
        return nil unless uri && !uri.empty?

        Header.parse_line("Contact: <#{uri}>")
      end

      # Builds the default Supported header for SUBSCRIBE when it is not already present.
      #
      # @param additional_headers [Array<RSIP::Message::Header::GenericHeader>] extra headers
      # @return [RSIP::Message::Header::GenericHeader, nil]
      def supported_header(additional_headers)
        return nil if header_present?(additional_headers, SUPPORTED_HEADER)

        Header.parse_line("Supported: #{EVENTLIST_OPTION_TAG}")
      end

      # Appends any caller-provided extra headers to the header array.
      #
      # @param headers [Array<RSIP::Message::Header::GenericHeader>] destination headers
      # @param additional_headers [Array<RSIP::Message::Header::GenericHeader>] extra headers
      # @return [void]
      def append_additional_headers(headers, additional_headers)
        return unless additional_headers.respond_to?(:each)

        additional_headers.each { |header| headers << header }
      end

      # Returns true when an array of headers already contains the given header name.
      #
      # @param headers [Array<RSIP::Message::Header::GenericHeader>] headers to inspect
      # @param name [String] canonical header name to match
      # @return [Boolean]
      def header_present?(headers, name)
        return false unless headers.respond_to?(:any?)

        headers.any? do |header|
          header_name = if header.respond_to?(:default_name) && header.default_name
                          header.default_name
                        else
                          header.key
                        end

          header_name.to_s.downcase == name
        end
      end

      # Returns true when the request method matches the expected SIP method token.
      #
      # @param request [RSIP::Message::SIPRequest] candidate request
      # @param method [String] expected method token
      # @return [Boolean]
      def request_method?(request, method)
        request.respond_to?(:method) && request.method.to_s.upcase == method
      end

      # Extracts the first semicolon-delimited token from a header value.
      #
      # @param request [RSIP::Message::SIPRequest] request to inspect
      # @param header_name [String] canonical header name
      # @return [String, nil]
      def header_token(request, header_name)
        headers = request.headers_by_key(header_name)
        return nil unless headers && !headers.empty?

        value = headers.first.value.to_s.strip
        return nil if value.empty?

        value.split(";", 2).first.to_s.strip
      end
    end
  end
end
