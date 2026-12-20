module RSIP
  module Message
    # Caller preference matching for RFC 3841 (with feature tags from RFC 3840).
    #
    # A contact carries feature tags as URI parameters (";+audio", ";+class=business").
    # An Accept-Contact or Reject-Contact header value carries a conjunction of
    # feature tags, plus the require and explicit flags. RFC 3841 Section 7.2.4
    # defines how a contact predicate is tested against those values.
    #
    # Extraction of the preferences from a request, the implicit preferences, and
    # the final q-value sort are proxy procedures that need a location service, so
    # they stay with the caller. This module answers the matching questions the
    # procedure is built from.
    #
    # This module provides:
    # - {.matches?}      -- whether the contact satisfies a predicate
    # - {.score}         -- fraction of predicate tags the contact satisfies
    # - {.reject_match?} -- whether a Reject-Contact value excludes the contact
    # - {.candidate?}    -- whether the contact survives Reject-Contact and require
    #
    # @see https://tools.ietf.org/html/rfc3841 RFC 3841
    module CallerPreferences
      extend self

      # RFC 3841 Section 7.2.4: angle brackets mark a case-sensitive string value.
      QUOTED_REGEXP = /\A<.*>\z/.freeze

      # RFC 3841 Section 7.2.4: numeric values are compared mathematically.
      NUMERIC_REGEXP = /\A-?\d+(?:\.\d+)?\z/.freeze

      # RFC 3841 Section 7.2.4: the comparison operators a predicate may carry.
      OPERATOR_REGEXP = /\A(>=|<=|!=|=|>|<)?(.*)\z/m.freeze

      # Returns true when the contact satisfies every tag of the predicate.
      #
      # @param contact [RSIP::Message::SIPURI] URI carrying the feature tags
      # @param accept_value [Hash] Accept-Contact value with "params"
      # @return [Boolean]
      def matches?(contact, accept_value)
        predicate = features_of(accept_value)
        return true if predicate.empty?

        predicate.all? { |tag, expected| feature_matches?(value_of(contact, tag), expected) }
      end

      # Returns the fraction of predicate tags the contact satisfies.
      #
      # RFC 3841 Section 7.2.4: with N terms in the predicate, each satisfied term
      # scores 1/N, so the score ranges from zero to one.
      #
      # @param contact [RSIP::Message::SIPURI]
      # @param accept_value [Hash] Accept-Contact value with "params"
      # @return [Float] score from 0.0 to 1.0
      def score(contact, accept_value)
        predicate = features_of(accept_value)
        return 1.0 if predicate.empty?

        matched = predicate.count { |tag, expected| feature_matches?(value_of(contact, tag), expected) }
        matched.to_f / predicate.size
      end

      # Returns true when a Reject-Contact value excludes the contact.
      #
      # RFC 3841 Section 7.2.4: a reject predicate that filters a tag the contact
      # does not carry is discarded, so only contacts that explicitly advertise
      # the unwanted features are excluded.
      #
      # @param contact [RSIP::Message::SIPURI]
      # @param reject_value [Hash] Reject-Contact value with "params"
      # @return [Boolean]
      def reject_match?(contact, reject_value)
        predicate = features_of(reject_value)
        return false if predicate.empty?
        return false if predicate.any? { |tag, _expected| value_of(contact, tag).nil? }

        predicate.all? { |tag, expected| feature_matches?(value_of(contact, tag), expected) }
      end

      # Returns true when the contact survives Reject-Contact and the require flag.
      #
      # RFC 3841 Section 7.2.4: a rejected contact leaves the target set, and a
      # contact that does not satisfy an Accept-Contact predicate leaves it too,
      # but only when that predicate carries the require flag.
      #
      # @param contact [RSIP::Message::SIPURI]
      # @param accept_value [Hash] Accept-Contact value with "params"
      # @param rejects [Array<Hash>] Reject-Contact values
      # @return [Boolean]
      def candidate?(contact, accept_value, rejects: [])
        return false if Array(rejects).any? { |reject| reject_match?(contact, reject) }
        return true unless flag?(accept_value, "require")

        matches?(contact, accept_value)
      end

      private

      # @param contact [RSIP::Message::SIPURI]
      # @param tag [String] lowercase feature tag name including its plus sign
      # @return [String, nil] the tag value held by the contact
      def value_of(contact, tag)
        params = contact.params || {}
        pair = params.find { |name, _value| name.to_s.downcase == tag }
        return nil if pair.nil?

        pair[1].nil? ? "true" : pair[1].to_s
      end

      # @param accept_value [Hash] header value with "params"
      # @return [Hash] lowercase feature tag name to expected value
      def features_of(accept_value)
        params = accept_value["params"] || accept_value[:params] || {}
        params.select { |name, _value| name.to_s.start_with?("+") }
              .each_with_object({}) { |(name, value), out| out[name.to_s.downcase] = value }
      end

      # @param accept_value [Hash] header value with "params"
      # @param name [String] flag name, "require" or "explicit"
      # @return [Boolean] true when the flag is present and not false
      def flag?(accept_value, name)
        params = accept_value["params"] || accept_value[:params] || {}
        params.any? do |key, value|
          key.to_s.downcase == name && value.to_s.downcase != "false"
        end
      end

      # Compares one feature tag value against the predicate.
      #
      # @param actual [String, nil] value the contact advertises
      # @param expected [String, nil] value the predicate asks for
      # @return [Boolean]
      def feature_matches?(actual, expected)
        return false if actual.nil?

        actual_text = unquote(actual.to_s)
        expected_text = unquote(expected.to_s)
        operator, operand = expected_text.match(OPERATOR_REGEXP).captures

        if quoted?(actual_text) || quoted?(expected_text)
          strip_brackets(actual_text) == strip_brackets(expected_text)
        elsif operator && NUMERIC_REGEXP.match?(actual_text) && NUMERIC_REGEXP.match?(operand.to_s)
          compare_numeric(actual_text.to_f, operator, operand.to_f)
        else
          actual_text.downcase == expected_text.downcase
        end
      end

      # @param text [String] value text
      # @return [String] the text without surrounding double quotes
      def unquote(text)
        return text unless text.length >= 2 && text.start_with?("\"") && text.end_with?("\"")

        text[1..-2]
      end

      # @param text [String] value text
      # @return [Boolean] true when the value is angle-bracketed
      def quoted?(text)
        QUOTED_REGEXP.match?(text)
      end

      # @param text [String] value text
      # @return [String] the text without surrounding angle brackets
      def strip_brackets(text)
        quoted?(text) ? text[1..-2] : text
      end

      # @param actual [Float] value the contact advertises
      # @param operator [String] comparison operator
      # @param expected [Float] value the predicate asks for
      # @return [Boolean]
      def compare_numeric(actual, operator, expected)
        case operator
        when ">=" then actual >= expected
        when "<=" then actual <= expected
        when ">" then actual > expected
        when "<" then actual < expected
        when "!=" then actual != expected
        else actual == expected
        end
      end
    end
  end
end
