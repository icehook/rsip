module RSIP
  module Message
    # Helpers for RFC 4412 (Resource-Priority).
    #
    # Resource-Priority marks a request as desiring prioritized access to
    # resources. Each r-value is "namespace.priority", where both parts are
    # case-insensitive tokens without periods, and a namespace may appear only
    # once per message (Section 3.1).
    #
    # Admitting or rejecting a request for lack of resources is local policy, so
    # this module stops at the protocol rules: reading the values, enforcing the
    # namespace rules, deciding when a 417 is mandatory, and building the
    # Accept-Resource-Priority header.
    #
    # This module provides:
    # - {.values}                 -- every r-value, lowercased and in order
    # - {.namespaces}             -- the namespaces of those values
    # - {.valid?}                 -- grammar and the one-namespace-per-message rule
    # - {.rejection_required?}    -- the Section 4.6.2 mandatory 417 condition
    # - {.add_accept_priorities}  -- appends Accept-Resource-Priority
    #
    # @see https://tools.ietf.org/html/rfc4412 RFC 4412
    module ResourcePriorityHelper
      extend self

      HEADER_NAME = "Resource-Priority".freeze
      ACCEPT_HEADER_NAME = "Accept-Resource-Priority".freeze

      # RFC 4412 Section 3.4: the option tag that turns a priority into a
      # requirement, carried in Require by a UAC and in Proxy-Require by a proxy.
      REQUIRE_HEADER_NAMES = %w[require proxy-require].freeze
      OPTION_TAG = "resource-priority".freeze

      # RFC 4412 Section 3.1: token-nodot.
      TOKEN_NODOT_REGEXP = /\A[-\w!%*+`'~]+\z/.freeze

      # Returns every r-value in the message, lowercased, in header order.
      #
      # RFC 4412 Section 3.1: values may be comma-separated, split across header
      # fields, or both, and their order has no significance.
      #
      # @param message [RSIP::Message::SIPRequest, RSIP::Message::SIPResponse]
      # @return [Array<String>] r-values such as "dsn.flash"
      def values(message)
        message.headers_by_key(HEADER_NAME.downcase)
               .flat_map { |header| header.value.to_s.split(/\s*,\s*/) }
               .map { |value| value.strip.downcase }
               .reject(&:empty?)
      end

      # @param message [RSIP::Message::SIPRequest, RSIP::Message::SIPResponse]
      # @return [Array<String>] namespace of each r-value, in order
      def namespaces(message)
        values(message).map { |value| value.split(".", 2).first.to_s }
      end

      # Returns true when every r-value is well formed and no namespace repeats.
      #
      # RFC 4412 Section 3.1: the parts are token-nodot, and a particular
      # namespace MUST NOT appear more than once in the same SIP message. A
      # message without the header field carries no r-value to violate either
      # rule, so it is valid.
      #
      # @param message [RSIP::Message::SIPRequest, RSIP::Message::SIPResponse]
      # @return [Boolean]
      def valid?(message)
        list = values(message)
        return true if list.empty?

        all_namespaces = namespaces(message)
        list.all? { |value| rvalue?(value) } && all_namespaces.uniq.size == all_namespaces.size
      end

      # Returns true when this actor understands at least one r-value.
      #
      # @param message [RSIP::Message::SIPRequest, RSIP::Message::SIPResponse]
      # @param supported_namespaces [Array<String>] namespaces this actor implements
      # @return [Boolean]
      def understood?(message, supported_namespaces)
        supported = Array(supported_namespaces).map { |namespace| namespace.to_s.downcase }
        namespaces(message).any? { |namespace| supported.include?(namespace) }
      end

      # Returns true when the request MUST be rejected with 417.
      #
      # RFC 4412 Section 4.6.2: an actor that understands none of the values
      # rejects with 417 only when Require carries the 'resource-priority' option
      # tag; otherwise it processes the request at default priority and MUST NOT
      # modify or delete the values.
      #
      # @param message [RSIP::Message::SIPRequest, RSIP::Message::SIPResponse]
      # @param supported_namespaces [Array<String>] namespaces this actor implements
      # @return [Boolean]
      def rejection_required?(message, supported_namespaces)
        return false if values(message).empty?
        return false unless option_tag_present?(message)

        !understood?(message, supported_namespaces)
      end

      # Appends an Accept-Resource-Priority header.
      #
      # RFC 4412 Section 3.2: the header enumerates the r-values the responder is
      # willing to process, comma-separated. Section 4.6.2 makes including it in a
      # 417 response optional.
      #
      # @param headers_array [Array<RSIP::Message::Header::GenericHeader>] header
      #   array to mutate
      # @param rvalues [Array<String>] r-values to accept
      # @return [RSIP::Message::Header::GenericHeader, nil] the appended header
      def add_accept_priorities(headers_array, rvalues)
        entries = Array(rvalues).map { |value| value.to_s.strip.downcase }.reject(&:empty?)
        return nil if entries.empty?

        list = entries.join(", ")
        header = Header.parse_line("#{ACCEPT_HEADER_NAME}: #{list}")
        headers_array << header
        header
      end

      private

      # @param value [String] lowercase r-value
      # @return [Boolean] true when both parts are token-nodot
      def rvalue?(value)
        namespace, priority = value.split(".", 2)
        return false if priority.nil?

        TOKEN_NODOT_REGEXP.match?(namespace.to_s) && TOKEN_NODOT_REGEXP.match?(priority.to_s)
      end

      # @param message [RSIP::Message::SIPRequest, RSIP::Message::SIPResponse]
      # @return [Boolean] true when Require or Proxy-Require lists the option tag
      def option_tag_present?(message)
        REQUIRE_HEADER_NAMES.any? do |name|
          message.headers_by_key(name).any? do |header|
            header.value.to_s.split(/\s*,\s*/).any? { |value| value.strip.downcase == OPTION_TAG }
          end
        end
      end
    end
  end
end
