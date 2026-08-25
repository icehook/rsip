# frozen_string_literal: true

module RSIP
  module Message
    # Represents a parsed tel: URI (RFC 3966).
    #
    # A tel: URI represents a telephone number. It may be a global number
    # (starting with +) or a local number (requiring a phone-context parameter
    # to disambiguate).  This class extends {SIPURI} with RFC 3966-specific
    # accessors.
    #
    # When the +phonelib+ gem is available, +valid?+, +possible?+, +to_e164+,
    # +country+, +national_format+, and +international_format+ provide full
    # validation and formatting.  Without phonelib, these methods fall back to
    # basic heuristics.
    #
    # RFC 3966 Section 5.1.1: global numbers start with "+" and are E.164
    # formatted.  Local numbers are context-dependent and require a
    # phone-context parameter.
    # RFC 3966 Section 5.1.8: +isub+ carries an ISDN subaddress.
    # RFC 3966 Section 5.1.9: +ext+ carries a dial-string extension.
    # RFC 4904: +tctx+ carries a trunk context.
    #
    # @example Parse a global tel URI
    #   uri = RSIP::Message::Parser.parse_uri("tel:+15551234567")
    #   uri.phone_number  # => "+15551234567"
    #   uri.global?       # => true
    #
    # @example Parse a local tel URI with phone-context
    #   uri = RSIP::Message::Parser.parse_uri("tel:5551234567;phone-context=+1")
    #   uri.local?           # => true
    #   uri.phone_context    # => "+1"
    #
    # @see https://tools.ietf.org/html/rfc3966 RFC 3966
    class TelURI < SIPURI
      # Attempt to load phonelib for validation/formatting; swallow LoadError.
      # @return [Boolean] true when phonelib is available
      def self.phonelib_available?
        return @phonelib_available if defined?(@phonelib_available)

        begin
          require "phonelib"
          @phonelib_available = true
        rescue LoadError
          @phonelib_available = false
        end
      end

      # Returns the raw phone number string from the URI user part.
      # @return [String]
      def phone_number
        u = user
        u.is_a?(SIPUser) ? u.user.to_s : ""
      end

      # Returns the phone-context parameter value, or nil when absent.
      # RFC 3966 Section 5.1.5: phone-context disambiguates local numbers.
      # @return [String, nil]
      def phone_context
        params["phone-context"]
      end

      # Returns the ISDN subaddress parameter value, or nil when absent.
      # RFC 3966 Section 5.1.8: isub carries the ISDN subaddress.
      # @return [String, nil]
      def isub
        params["isub"]
      end

      # Returns the extension parameter value, or nil when absent.
      # RFC 3966 Section 5.1.9: ext carries the dial-string extension.
      # @return [String, nil]
      def extension
        params["ext"]
      end

      # Returns the trunk context parameter value, or nil when absent.
      # RFC 4904: tctx identifies the trunk group context.
      # @return [String, nil]
      def tctx
        params["tctx"]
      end

      # Returns true when this is a global number (starts with +).
      # RFC 3966 Section 5.1.1: global numbers are E.164 formatted.
      # @return [Boolean]
      def global?
        phone_number.start_with?("+")
      end

      # Returns true when this is a local number (does not start with +).
      # RFC 3966 Section 5.1.5: local numbers require a phone-context.
      # @return [Boolean]
      def local?
        !global?
      end

      # Returns true when the phone number is valid according to phonelib.
      # Falls back to a basic E.164 check when phonelib is unavailable.
      #
      # @return [Boolean]
      def valid?
        if self.class.phonelib_available?
          _phonelib_parse.valid?
        else
          global? && phone_number.match?(/\A\+[1-9]\d{6,14}\z/)
        end
      end

      # Returns true when the phone number is possible (may be unallocated).
      # Falls back to {#valid?} when phonelib is unavailable.
      #
      # @return [Boolean]
      def possible?
        if self.class.phonelib_available?
          _phonelib_parse.possible?
        else
          valid?
        end
      end

      # Returns the E.164 formatted phone number string.
      # For local numbers, the phone-context is prepended if present.
      # Uses phonelib when available; otherwise returns the raw number.
      #
      # @return [String]
      def to_e164
        if global?
          if self.class.phonelib_available?
            _phonelib_parse.e164
          else
            phone_number
          end
        elsif phone_context && phone_context.start_with?("+")
          # Construct E.164 from phone-context + local number.
          "#{phone_context}#{phone_number}"
        else
          phone_number
        end
      end

      # Returns the two-letter country code (e.g., "US", "GB"), or nil.
      # Returns nil when phonelib is unavailable.
      #
      # @return [String, nil]
      def country
        return nil unless self.class.phonelib_available?

        cc = _phonelib_parse.country
        cc.is_a?(Symbol) ? cc.to_s : cc
      end

      # Returns the phone number formatted for national dialing.
      # Returns the raw phone number when phonelib is unavailable.
      #
      # @return [String]
      def national_format
        self.class.phonelib_available? ? _phonelib_parse.national : phone_number
      end

      # Returns the phone number formatted for international dialing.
      # Returns the raw phone number when phonelib is unavailable.
      #
      # @return [String]
      def international_format
        self.class.phonelib_available? ? _phonelib_parse.international : phone_number
      end

      # RFC 3966 Section 6 — Equality comparison.
      #
      # Global numbers: compare as E.164 (after normalization).
      # Local numbers: compare as phone-number + phone-context pair.
      #
      # @param other [Object] the object to compare against
      # @return [Boolean]
      def ==(other)
        return false unless other.is_a?(TelURI)

        if global? && other.global?
          to_e164 == other.to_e164
        else
          phone_number == other.phone_number &&
            phone_context == other.phone_context &&
            isub == other.isub &&
            extension == other.extension
        end
      end

      # Returns a plain Ruby Hash representation of this tel URI.
      #
      # @return [Hash] with keys: "schema", "phone_number", "global",
      #   "phone_context", "isub", "extension", "tctx", "valid", "e164",
      #   "country", "params", "full"
      def to_h
        {
          "schema"         => "tel",
          "phone_number"   => phone_number,
          "global"         => global?,
          "phone_context"  => phone_context,
          "isub"           => isub,
          "extension"      => extension,
          "tctx"           => tctx,
          "valid"          => valid?,
          "e164"           => to_e164,
          "country"        => country,
          "params"         => params.to_h,
          "full"           => full
        }
      end

      private

      # Parses the phone number with phonelib.  For local numbers with a global
      # phone-context, the constructed E.164 form is used.
      #
      # @return [Phonelib::Phone, nil]
      def _phonelib_parse
        @_phonelib_parse ||= begin
          number = global? ? phone_number : to_e164
          Phonelib.parse(number)
        end
      end
    end
  end
end