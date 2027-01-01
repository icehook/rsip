module RSIP
  module Message
    # Registry of SIP header classes and parsing utilities.
    #
    # This module provides:
    # - Concrete header subclasses for all RFC 3261 headers (To, From, Via, etc.)
    # - {STANDARD_FORMAT} and {COMPACT_FORMAT} lookup tables mapping header names to classes
    # - The {.parse_line} factory method for creating header objects from raw lines
    # - The {.order_by_line_number} sorter for maintaining RFC-required header order
    #
    # @see GenericHeader
    module Header
      extend self

      # Matches "Key: value" header lines per RFC 3261 Section 7.3.
      LINE_MATCH_REGEXP = /^(\S*?)\s*:\s*([\s\S]*)$/.freeze
      # Matches a string containing only decimal digits.
      NUMERIC_HEADER_REGEXP = /^\d+$/.freeze
      # Matches the "type/subtype" portion of a Content-Type value.
      CONTENT_TYPE_REGEXP = %r{^([^/\s]+)/([^;\s]+)}.freeze
      # Matches a whole media type value: type/subtype plus optional parameters.
      # RFC 3261 Section 25: media-type = m-type SLASH m-subtype *(SEMI m-parameter).
      CONTENT_TYPE_FULL_REGEXP = %r{\A[^/\s]+/[^;\s]+(?:\s*;\s*[^=;,\s]+\s*=\s*(?:"[^"]*"|[^;\s]*))*\s*\z}.freeze
      # Matches each ";key=value" or ";key="value"" parameter in a Content-Type value.
      CONTENT_TYPE_PARAM_REGEXP = /;\s*([^=;\s]+)\s*=\s*(?:"([^"]*)"|((?:[^;\s"])*))/.freeze
      # Matches the scheme and parameters of a WWW-Authenticate or Authorization header.
      AUTH_CHALLENGE_REGEXP = /^(\S+)\s+(.*)/m.freeze
      # Matches each auth parameter in the form key=value or key="value".
      AUTH_PARAM_REGEXP = /([^=,\s]+)\s*=\s*(?:"([^"]*)"|((?:[^\s,"])*))/.freeze

      # RFC 3323 Section 4.2: priv-values are ";"-separated. "," is accepted too, as a
      # sender error the lenient parser tolerates. See #tokenize_privacy_values.
      PRIVACY_VALUE_SEPARATOR_REGEXP = /\s*[;,]\s*/.freeze

      # RFC 3323 Section 4.2: the separator RSIP emits when building a Privacy header.
      PRIVACY_VALUE_SEPARATOR = ";".freeze

      # Splits a comma-separated header value into individual tokens.
      # Ignores nil and empty tokens.
      #
      # @param value [String] raw comma-separated header value (e.g., "text/plain, application/sdp")
      # @return [Array<String>] individual token strings
      def tokenize_comma_separated(value)
        value.to_s.split(/\s*,\s*/).collect { |token| token.to_s.strip }.reject(&:empty?)
      end

      # Splits an RFC 3323 Privacy header value into priv-value tokens.
      #
      # RFC 3323 Section 4.2: Privacy-hdr = "Privacy" HCOLON priv-value *(";" priv-value).
      # The separator is ";", not the "," used by most SIP list headers. Because Privacy
      # is not a comma-separated list header, RFC 3261 Section 7.3.1 does not permit
      # combining several Privacy headers onto one comma-separated line, so a comma here
      # is always a sender error. Lenient parsing accepts it anyway.
      #
      # @param value [String, nil] raw Privacy header value (e.g., "id;critical")
      # @return [Array<String>] individual priv-value tokens
      def tokenize_privacy_values(value)
        value.to_s.split(PRIVACY_VALUE_SEPARATOR_REGEXP).collect { |token| token.to_s.strip }.reject(&:empty?)
      end

      # Parses a ";"-delimited parameter string into a Hash.
      # Valueless parameters -- feature tag flags such as "+audio" or "require" --
      # are normalized to the string "true" per RFC 3841 Section 9.2.
      # Quoted values have their surrounding quotes removed.
      #
      # @param value [String, nil] raw parameter string (e.g., ";+audio;alg=hmac-sha-1")
      # @return [Hash] parameter name to value
      def parse_parameter_string(value)
        params = {}

        value.to_s.split(";").each do |part|
          segment = part.strip
          next if segment.empty?

          key, raw = segment.split("=", 2)
          params[key.to_s.strip] = if raw.nil?
                                     "true"
                                   else
                                     raw.strip.delete_prefix("\"").delete_suffix("\"")
                                   end
        end

        params
      end

      # Splits one header entry into its leading token and parameter Hash.
      # An angle-bracketed URI is extracted whole, so semicolons inside the
      # URI are not mistaken for parameter delimiters.
      #
      # @param entry [String] one entry (e.g., "<sip:alice@example.com;lr>;+audio")
      # @return [Array(String, Hash)] leading token and its parameters
      def split_entry_params(entry)
        text = entry.to_s.strip
        bracketed = text.match(/\A<([^>]*)>\s*(.*)\z/m)

        return [bracketed[1].strip, parse_parameter_string(bracketed[2])] if bracketed

        head, _, rest = text.partition(";")

        [head.strip, parse_parameter_string(rest)]
      end

      # Splits a comma-separated header value while preserving quoted strings
      # and angle-bracket URI segments that may themselves contain commas.
      #
      # @param value [String, nil] raw comma-separated header value
      # @return [Array<String>] individual entry strings
      def split_header_values(value)
        entries = []
        current = ""
        in_quotes = false
        angle_depth = 0

        value.to_s.each_char do |char|
          case char
          when "\""
            in_quotes = !in_quotes
            current << char
          when "<"
            angle_depth += 1 unless in_quotes
            current << char
          when ">"
            angle_depth -= 1 if !in_quotes && angle_depth.positive?
            current << char
          when ","
            if in_quotes || angle_depth.positive?
              current << char
            else
              token = current.strip
              entries << token unless token.empty?
              current = ""
            end
          else
            current << char
          end
        end

        token = current.strip
        entries << token unless token.empty?
        entries
      end

      # Parses a WWW-Authenticate, Authorization, Proxy-Authenticate, or
      # Proxy-Authorization header value into a structured ParsedValue.
      #
      # @param v [String, nil] raw authentication header value
      # @return [ParsedValue] wrapping a Hash with "scheme" and "params" keys,
      #   or wrapping the raw string when the format is not recognized
      def parse_auth_value(v)
        return unless v

        m = v.to_s.strip.match(AUTH_CHALLENGE_REGEXP)
        return ParsedValue.new(v) unless m

        params = {}
        m[2].to_s.scan(AUTH_PARAM_REGEXP) { |key, quoted, unquoted| params[key] = quoted || unquoted || "" }

        ParsedValue.new({ "scheme" => m[1], "params" => params })
      end

      # Header for the To field.
      # RFC 3261 Section 20.39: identifies the logical recipient of the request.
      # Compact form: "t"
      class ToHeader < GenericHeader
        # @param v [String, nil] raw header value
        # @return [ParsedValue] wrapping the parsed {SIPURI}, or nil
        def self.parse_value(v, _options = {})
          ParsedValue.new Parser.parse_address_of_record(v)
        end

        # @return [String] "To"
        def default_name
          "To"
        end

        # @return [String] "t" (RFC 3261 Section 20, compact form)
        def compact_name
          "t"
        end
      end

      # Header for the From field.
      # RFC 3261 Section 20.20: indicates the logical identity of the initiator.
      # Compact form: "f"
      class FromHeader < GenericHeader
        # @param v [String, nil] raw header value
        # @return [ParsedValue] wrapping the parsed {SIPURI}, or nil
        def self.parse_value(v, _options = {})
          ParsedValue.new Parser.parse_address_of_record(v)
        end

        # @return [String] "From"
        def default_name
          "From"
        end

        # @return [String] "f" (RFC 3261 Section 20, compact form)
        def compact_name
          "f"
        end
      end

      # Header for the Contact field.
      # RFC 3261 Section 20.10: conveys a URI at which the sender can be contacted.
      # Accepts a comma-separated list of URIs.
      # Compact form: "m"
      class ContactHeader < GenericHeader
        # RFC 3840 Section 9 places feature tags on the Contact header rather than
        # inside the URI, so any "+" parameter trailing the angle brackets is merged
        # onto the parsed URI where {SIPURI#feature_tags} can reach it. Non-feature
        # parameters such as "expires" and "q" stay header parameters.
        #
        # @param v [String, nil] raw header value (may be comma-separated)
        # @return [ParsedValue] wrapping an Array of parsed {SIPURI} objects, or nil
        def self.parse_value(v, _options = {})
          return unless v

          ParsedValue.new(Header.split_header_values(v).collect do |entry|
            uri = Parser.parse_address_of_record(entry)
            next uri unless uri

            Header.split_entry_params(entry).last.each do |name, value|
              uri.params[name] = value if name.start_with?("+")
            end

            uri
          end)
        end

        # @return [String] "Contact"
        def default_name
          "Contact"
        end

        # @return [String] "m" (RFC 3261 Section 20, compact form)
        def compact_name
          "m"
        end
      end

      # Header for the Route field.
      # RFC 3261 Section 20.34: used to force routing through a listed set of proxies.
      # Accepts a comma-separated list of URIs.
      class RouteHeader < GenericHeader
        # @param v [String, nil] raw header value (may be comma-separated)
        # @return [ParsedValue] wrapping an Array of parsed {SIPURI} objects, or nil
        def self.parse_value(v, _options = {})
          ParsedValue.new(v.split(/\s*,\s*/).collect { |d| Parser.parse_address_of_record(d) }) if v
        end

        # @return [String] "Route"
        def default_name
          "Route"
        end
      end

      # Header for the Record-Route field.
      # RFC 3261 Section 20.30: inserted by proxies to ensure future requests remain routed through them.
      # Accepts a comma-separated list of URIs.
      class RecordRouteHeader < GenericHeader
        # @param v [String, nil] raw header value (may be comma-separated)
        # @return [ParsedValue] wrapping an Array of parsed {SIPURI} objects, or nil
        def self.parse_value(v, _options = {})
          ParsedValue.new(v.split(/\s*,\s*/).collect { |d| Parser.parse_address_of_record(d) }) if v
        end

        # @return [String] "Record-Route"
        def default_name
          "Record-Route"
        end
      end

      # Header for the CSeq field.
      # RFC 3261 Section 20.16: contains a sequence number and method name.
      # Used to identify and order transactions within a dialog.
      class CSeqHeader < GenericHeader
        # @param v [String, nil] raw header value (e.g., "314159 INVITE")
        # @return [ParsedValue] wrapping a Hash with "seq" (Integer) and "method" (String) keys, or nil
        def self.parse_value(v, _options = {})
          m = v.match(/(\d+)\s*(\S+)/) if v

          return unless m

          ParsedValue.new({ "seq" => (m[1].to_i if m[1]), "method" => m[2] })
        end

        # @return [String] "CSeq"
        def default_name
          "CSeq"
        end
      end

      # Header for the Refer-To field.
      # RFC 3515 Section 2.1: identifies the resource the recipient is to contact.
      class ReferToHeader < GenericHeader
        # @param v [String, nil] raw header value
        # @return [ParsedValue] wrapping the parsed {SIPURI}, or nil
        def self.parse_value(v, _options = {})
          ParsedValue.new Parser.parse_address_of_record(v)
        end

        # @return [String] "Refer-To"
        def default_name
          "Refer-To"
        end
      end

      # Header for the Via field.
      # RFC 3261 Section 20.42: indicates the path taken by the request and where responses should be sent.
      # Compact form: "v"
      class ViaHeader < GenericHeader
        # Matches the base Via transport line: SIP/version/protocol host[:port]
        # RFC 3261 Section 20.42: Via = "Via" HCOLON via-parm *(COMMA via-parm)
        VIA_BASE_REGEXP = %r{SIP\s*/\s*(\d+\.\d+)\s*/\s*(\S+)\s+([^\s;:]+)(?:\s*:\s*(\d+))?}.freeze
        # Matches each ;key or ;key=value parameter segment after the host:port
        # RFC 3261 Section 20.42: via-params include branch, maddr, received, ttl, rport.
        VIA_PARAM_REGEXP = /;([^;=\s]+)(?:=([^;]*))?/.freeze

        # @param v [String, nil] raw header value
        # @return [ParsedValue] wrapping a Hash with "version", "protocol", "host", "port", "params" keys, or nil
        def self.parse_value(v, _options = {})
          m = v.match(VIA_BASE_REGEXP) if v

          return unless m

          params = {}
          v[m.end(0)..-1].scan(VIA_PARAM_REGEXP).each do |k, val|
            params[k.strip] = val.to_s.strip
          end

          ParsedValue.new({ "version" => m[1], "protocol" => m[2], "host" => m[3],
                            "port" => (m[4].to_i unless m[4].nil? || m[4].empty?),
                            "params" => params })
        end

        # @return [String] "Via"
        def default_name
          "Via"
        end

        # @return [String] "v" (RFC 3261 Section 20, compact form)
        def compact_name
          "v"
        end
      end

      # Header for the Call-ID field.
      # RFC 3261 Section 20.8: unique identifier for all messages within a SIP dialog.
      # Compact form: "i"
      class CallIDHeader < GenericHeader
        # @return [String] "Call-ID"
        def default_name
          "Call-ID"
        end

        # @return [String] "i" (RFC 3261 Section 20, compact form)
        def compact_name
          "i"
        end
      end

      # Header for the P-Asserted-Identity field.
      # RFC 3325 Section 9.1: conveys the identity of the user sending a SIP message
      # as verified by a trusted proxy in a private network.
      class PAssertedIdentityHeader < GenericHeader
        # @param v [String, nil] raw header value
        # @return [ParsedValue] wrapping the parsed {SIPURI}, or nil
        def self.parse_value(v, _options = {})
          ParsedValue.new Parser.parse_address_of_record(v)
        end

        # @return [String] "P-Asserted-Identity"
        def default_name
          "P-Asserted-Identity"
        end
      end

      # Header for the P-Charge-Info field.
      # RFC 8496 Section 3: conveys the identity of the party to be charged for the call.
      class PChargeInfoHeader < GenericHeader
        # @param v [String, nil] raw header value
        # @return [ParsedValue] wrapping the parsed {SIPURI}, or nil
        def self.parse_value(v, _options = {})
          ParsedValue.new Parser.parse_address_of_record(v)
        end

        # @return [String] "P-Charge-Info"
        def default_name
          "P-Charge-Info"
        end
      end

      # Header for the P-Preferred-Identity field.
      # RFC 3325 Section 9.2: conveys the identity the user sending the request prefers to use.
      class PPreferredIdentityHeader < GenericHeader
        # @param v [String, nil] raw header value
        # @return [ParsedValue] wrapping the parsed {SIPURI}, or nil
        def self.parse_value(v, _options = {})
          ParsedValue.new Parser.parse_address_of_record(v)
        end

        # @return [String] "P-Preferred-Identity"
        def default_name
          "P-Preferred-Identity"
        end
      end

      # Header for the Max-Forwards field.
      # RFC 3261 Section 20.22: limits the number of times a request can be forwarded.
      # Parsed value is the Integer count.
      class MaxForwardsHeader < GenericHeader
        # @param v [String, nil] raw header value
        # @return [ParsedValue] wrapping an Integer, or nil
        def self.parse_value(v, _options = {})
          ParsedValue.new(v.to_i) if v
        end

        # @return [String] "Max-Forwards"
        def default_name
          "Max-Forwards"
        end
      end

      # Header for the Content-Type field.
      # RFC 3261 Section 20.15: indicates the media type of the message body.
      # Compact form: "c"
      class ContentTypeHeader < GenericHeader
        # @param v [String, nil] raw header value (e.g., "application/sdp")
        # @return [ParsedValue] wrapping a Hash with "type", "subtype", "params" keys,
        #   or wrapping the raw string when type/subtype cannot be parsed
        def self.parse_value(v, _options = {})
          return unless v

          m = v.to_s.strip.match(CONTENT_TYPE_REGEXP)
          return ParsedValue.new(v) unless m

          params = {}
          v.to_s.scan(CONTENT_TYPE_PARAM_REGEXP) { |k, quoted, unquoted| params[k] = quoted || unquoted || "" }

          ParsedValue.new({ "type" => m[1], "subtype" => m[2], "params" => params })
        end

        # @return [String] "Content-Type"
        def default_name
          "Content-Type"
        end

        # @return [String] "c" (RFC 3261 Section 20, compact form)
        def compact_name
          "c"
        end
      end

      # Header for the Content-Length field.
      # RFC 3261 Section 20.14: indicates the byte count of the message body.
      # Compact form: "l"
      class ContentLengthHeader < GenericHeader
        # @param v [String, nil] raw header value
        # @return [ParsedValue] wrapping an Integer byte count, or nil
        def self.parse_value(v, _options = {})
          ParsedValue.new(v.to_i) if v
        end

        # @return [String] "Content-Length"
        def default_name
          "Content-Length"
        end

        # @return [String] "l" (RFC 3261 Section 20, compact form)
        def compact_name
          "l"
        end
      end

      # Header for the Supported field.
      # RFC 3261 Section 20.37: lists the option tags the UAC or UAS supports.
      # Compact form: "k"
      class SupportedHeader < GenericHeader
        # @param v [String, nil] raw header value (comma-separated option tags)
        # @return [ParsedValue] wrapping an Array of option tag strings, or nil
        def self.parse_value(v, _options = {})
          ParsedValue.new(Header.tokenize_comma_separated(v)) if v
        end

        # @return [String] "Supported"
        def default_name
          "Supported"
        end

        # @return [String] "k" (RFC 3261 Section 20, compact form)
        def compact_name
          "k"
        end
      end

      # Header for the Allow field.
      # RFC 3261 Section 20.5: lists the set of methods supported by the UA.
      class AllowHeader < GenericHeader
        # @param v [String, nil] raw header value (comma-separated method names)
        # @return [ParsedValue] wrapping an Array of method name strings, or nil
        def self.parse_value(v, _options = {})
          ParsedValue.new(Header.tokenize_comma_separated(v)) if v
        end

        # @return [String] "Allow"
        def default_name
          "Allow"
        end
      end

      # Header for the Accept field.
      # RFC 3261 Section 20.1: lists media types acceptable in the response body.
      class AcceptHeader < GenericHeader
        # @param v [String, nil] raw header value (comma-separated media types)
        # @return [ParsedValue] wrapping an Array of media type strings, or nil
        def self.parse_value(v, _options = {})
          ParsedValue.new(Header.tokenize_comma_separated(v)) if v
        end

        # @return [String] "Accept"
        def default_name
          "Accept"
        end
      end

      # Header for the Accept-Encoding field.
      # RFC 3261 Section 20.2: lists content codings acceptable in the response body.
      class AcceptEncodingHeader < GenericHeader
        # @param v [String, nil] raw header value (comma-separated coding names)
        # @return [ParsedValue] wrapping an Array of coding name strings, or nil
        def self.parse_value(v, _options = {})
          ParsedValue.new(Header.tokenize_comma_separated(v)) if v
        end

        # @return [String] "Accept-Encoding"
        def default_name
          "Accept-Encoding"
        end
      end

      # Header for the Accept-Language field.
      # RFC 3261 Section 20.3: lists natural languages acceptable in the response.
      class AcceptLanguageHeader < GenericHeader
        # @param v [String, nil] raw header value (comma-separated language tags)
        # @return [ParsedValue] wrapping an Array of language tag strings, or nil
        def self.parse_value(v, _options = {})
          ParsedValue.new(Header.tokenize_comma_separated(v)) if v
        end

        # @return [String] "Accept-Language"
        def default_name
          "Accept-Language"
        end
      end

      # Header for the Expires field.
      # RFC 3261 Section 20.19: gives the relative time after which the message expires.
      # Parsed value is the Integer seconds count.
      class ExpiresHeader < GenericHeader
        # @param v [String, nil] raw header value
        # @return [ParsedValue] wrapping an Integer second count, or nil
        def self.parse_value(v, _options = {})
          ParsedValue.new(v.to_i) if v
        end

        # @return [String] "Expires"
        def default_name
          "Expires"
        end
      end

      # Header for the Date field.
      # RFC 3261 Section 20.17: reflects the date and time when the request was sent.
      # Value is stored as-is (not parsed into a Time object).
      class DateHeader < GenericHeader
        # @return [String] "Date"
        def default_name
          "Date"
        end
      end

      # Header for the Require field.
      # RFC 3261 Section 20.32: lists the option tags the UAC requires the UAS to support.
      class RequireHeader < GenericHeader
        # @param v [String, nil] raw header value (comma-separated option tags)
        # @return [ParsedValue] wrapping an Array of option tag strings, or nil
        def self.parse_value(v, _options = {})
          ParsedValue.new(Header.tokenize_comma_separated(v)) if v
        end

        # @return [String] "Require"
        def default_name
          "Require"
        end
      end

      # Header for the Proxy-Require field.
      # RFC 3261 Section 20.29: lists option tags that proxies must understand.
      class ProxyRequireHeader < GenericHeader
        # @param v [String, nil] raw header value (comma-separated option tags)
        # @return [ParsedValue] wrapping an Array of option tag strings, or nil
        def self.parse_value(v, _options = {})
          ParsedValue.new(Header.tokenize_comma_separated(v)) if v
        end

        # @return [String] "Proxy-Require"
        def default_name
          "Proxy-Require"
        end
      end

      # Header for the Unsupported field.
      # RFC 3261 Section 20.40: lists option tags not supported by a UAS.
      # Typically returned in 420 Bad Extension responses.
      class UnsupportedHeader < GenericHeader
        # @param v [String, nil] raw header value (comma-separated option tags)
        # @return [ParsedValue] wrapping an Array of option tag strings, or nil
        def self.parse_value(v, _options = {})
          ParsedValue.new(Header.tokenize_comma_separated(v)) if v
        end

        # @return [String] "Unsupported"
        def default_name
          "Unsupported"
        end
      end

      # Header for the User-Agent field.
      # RFC 3261 Section 20.41: contains information about the UAC originating the request.
      # Value is stored as-is (not parsed further).
      class UserAgentHeader < GenericHeader
        # @return [String] "User-Agent"
        def default_name
          "User-Agent"
        end
      end

      # Header for the Server field.
      # RFC 3261 Section 20.35: contains information about the software used by the UAS.
      # Value is stored as-is (not parsed further).
      class ServerHeader < GenericHeader
        # @return [String] "Server"
        def default_name
          "Server"
        end
      end

      # Header for the Warning field.
      # RFC 3261 Section 20.43: carries additional information about the status of a response.
      # Parsed into a Hash with "code", "agent", and "text" keys.
      class WarningHeader < GenericHeader
        # @param v [String, nil] raw header value (e.g., "307 isi.edu "Session parameter 'foo' not understood"")
        # @return [ParsedValue] wrapping a Hash with "code" (Integer), "agent" (String), "text" (String),
        #   or wrapping the raw string when the format is not recognized
        def self.parse_value(v, _options = {})
          m = v.to_s.match(/^(\d{3})\s+(\S+)\s+"([^"]+)"\s*$/)

          if m
            ParsedValue.new({ "code" => m[1].to_i, "agent" => m[2], "text" => m[3] })
          elsif v
            ParsedValue.new(v)
          end
        end

        # @return [String] "Warning"
        def default_name
          "Warning"
        end
      end

      # Header for the Subject field.
      # RFC 3261 Section 20.36: provides a summary or description of the call.
      # Compact form: "s"
      class SubjectHeader < GenericHeader
        # @return [String] "Subject"
        def default_name
          "Subject"
        end

        # @return [String] "s" (RFC 3261 Section 20, compact form)
        def compact_name
          "s"
        end
      end

      # Header for the Min-Expires field.
      # RFC 3261 Section 20.23: defines the minimum refresh interval supported by the registrar.
      # Parsed value is the Integer seconds count. In strict mode, non-numeric values raise {SIPParserError}.
      class MinExpiresHeader < GenericHeader
        # @param v [String, nil] raw header value
        # @param options [Hash] parsing options
        # @option options [Boolean] :strict (false) raise {SIPParserError} for non-numeric values
        # @return [ParsedValue, nil] wrapping an Integer, or nil for blank/non-numeric values
        # @raise [SIPParserError] in strict mode when the value is not a non-negative integer
        def self.parse_value(v, options = {})
          return unless v

          value_str = v.to_s.strip
          return if value_str.empty?

          unless value_str =~ NUMERIC_HEADER_REGEXP
            if options && options[:strict]
              raise RSIP::SIPParserError, "Invalid Min-Expires header value: #{v.inspect}"
            end
            return
          end

          ParsedValue.new(value_str.to_i)
        end

        # @return [String] "Min-Expires"
        def default_name
          "Min-Expires"
        end
      end

      # Header for the Content-Encoding field.
      # RFC 3261 Section 20.13: lists the content codings applied to the message body.
      # Compact form: "e"
      class ContentEncodingHeader < GenericHeader
        # @param v [String, nil] raw header value (comma-separated coding names)
        # @return [ParsedValue] wrapping an Array of coding name strings, or nil
        def self.parse_value(v, _options = {})
          ParsedValue.new(Header.tokenize_comma_separated(v)) if v
        end

        # @return [String] "Content-Encoding"
        def default_name
          "Content-Encoding"
        end

        # @return [String] "e" (RFC 3261 Section 20, compact form)
        def compact_name
          "e"
        end
      end

      # Header for the Reply-To field.
      # RFC 3261 Section 20.31: identifies a URI where the called party can be reached.
      class ReplyToHeader < GenericHeader
        # @param v [String, nil] raw header value
        # @return [ParsedValue] wrapping the parsed {SIPURI}, or nil
        def self.parse_value(v, _options = {})
          ParsedValue.new Parser.parse_address_of_record(v)
        end

        # @return [String] "Reply-To"
        def default_name
          "Reply-To"
        end
      end

      # Header for the Retry-After field.
      # RFC 3261 Section 20.33: used to indicate how long a service is expected to be unavailable.
      # Parsed value is the Integer seconds count.
      class RetryAfterHeader < GenericHeader
        # @param v [String, nil] raw header value
        # @return [ParsedValue] wrapping an Integer second count, or nil
        def self.parse_value(v, _options = {})
          ParsedValue.new(v.to_i) if v
        end

        # @return [String] "Retry-After"
        def default_name
          "Retry-After"
        end
      end

      # Header for the WWW-Authenticate field.
      # RFC 3261 Section 20.44: used by servers to challenge the client for credentials.
      # RFC 3261 Section 22.2: HTTP Digest authentication used for SIP authentication.
      class WWWAuthenticateHeader < GenericHeader
        # @param v [String, nil] raw header value
        # @return [ParsedValue] wrapping a Hash with "scheme" and "params" keys
        def self.parse_value(v, _options = {})
          Header.parse_auth_value(v)
        end

        # @return [String] "WWW-Authenticate"
        def default_name
          "WWW-Authenticate"
        end
      end

      # Header for the Authorization field.
      # RFC 3261 Section 20.7: contains credentials for authenticating the UAC.
      # RFC 3261 Section 22.2: HTTP Digest authentication used for SIP authentication.
      class AuthorizationHeader < GenericHeader
        # @param v [String, nil] raw header value
        # @return [ParsedValue] wrapping a Hash with "scheme" and "params" keys
        def self.parse_value(v, _options = {})
          Header.parse_auth_value(v)
        end

        # @return [String] "Authorization"
        def default_name
          "Authorization"
        end
      end

      # Header for the Proxy-Authenticate field.
      # RFC 3261 Section 20.27: used by proxies to challenge the client for credentials.
      # RFC 3261 Section 22.3: proxy authentication using HTTP Digest.
      class ProxyAuthenticateHeader < GenericHeader
        # @param v [String, nil] raw header value
        # @return [ParsedValue] wrapping a Hash with "scheme" and "params" keys
        def self.parse_value(v, _options = {})
          Header.parse_auth_value(v)
        end

        # @return [String] "Proxy-Authenticate"
        def default_name
          "Proxy-Authenticate"
        end
      end

      # Header for the Proxy-Authorization field.
      # RFC 3261 Section 20.28: contains credentials for authenticating the UAC with a proxy.
      # RFC 3261 Section 22.3: proxy authentication using HTTP Digest.
      class ProxyAuthorizationHeader < GenericHeader
        # @param v [String, nil] raw header value
        # @return [ParsedValue] wrapping a Hash with "scheme" and "params" keys
        def self.parse_value(v, _options = {})
          Header.parse_auth_value(v)
        end

        # @return [String] "Proxy-Authorization"
        def default_name
          "Proxy-Authorization"
        end
      end

      # Header for the Identity field.
      # RFC 8224 Section 4: carries a signed PASSporT token and parameters used
      # to validate caller identity (for example info, alg, and ppt).
      class IdentityHeader < GenericHeader
        # @param v [String, nil] raw Identity header value
        # @return [ParsedValue] wrapping a Hash with "passport" and "params" keys
        def self.parse_value(v, _options = {})
          return unless v

          segments = v.to_s.split(";")
          passport = segments.shift.to_s.strip
          params = {}

          segments.each do |segment|
            key, raw = segment.split("=", 2)
            next if key.nil? || key.strip.empty?

            val = raw.to_s.strip
            val = val[1..-2] if val.start_with?("<") && val.end_with?(">")
            val = val[1..-2] if val.start_with?('"') && val.end_with?('"')
            params[key.strip.downcase] = val
          end

          ParsedValue.new({ "passport" => passport, "params" => params })
        end

        # @return [String] "Identity"
        def default_name
          "Identity"
        end
      end
      # Header for the Alert-Info field.
      # RFC 3261 Section 20.4: provides a pointer to an alternative ring tone or ringback tone.
      # Value is a comma-separated list of URI references with optional parameters.
      # Value is stored as-is (not parsed further).
      class AlertInfoHeader < GenericHeader
        # @param v [String, nil] raw header value (e.g., "<http://www.example.com/sounds/moo.wav>")
        # @return [ParsedValue] wrapping the raw value string, or nil
        def self.parse_value(v, _options = {})
          ParsedValue.new(v) if v
        end

        # @return [String] "Alert-Info"
        def default_name
          "Alert-Info"
        end
      end

      # Header for the Call-Info field.
      # RFC 3261 Section 20.9: provides additional information about the caller or callee.
      # Value is a comma-separated list of URI references with optional parameters.
      # Value is stored as-is (not parsed further).
      class CallInfoHeader < GenericHeader
        # @param v [String, nil] raw header value (e.g., "<http://www.example.com/alice/photo.jpg> ;purpose=icon")
        # @return [ParsedValue] wrapping the raw value string, or nil
        def self.parse_value(v, _options = {})
          ParsedValue.new(v) if v
        end

        # @return [String] "Call-Info"
        def default_name
          "Call-Info"
        end
      end

      # Header for the Error-Info field.
      # RFC 3261 Section 20.18: provides a pointer to additional information about the error status response.
      # Value is a comma-separated list of URI references with optional parameters.
      # Value is stored as-is (not parsed further).
      class ErrorInfoHeader < GenericHeader
        # @param v [String, nil] raw header value (e.g., "<sip:not-in-service-recording@atlanta.com>")
        # @return [ParsedValue] wrapping the raw value string, or nil
        def self.parse_value(v, _options = {})
          ParsedValue.new(v) if v
        end

        # @return [String] "Error-Info"
        def default_name
          "Error-Info"
        end
      end

      # Header for the In-Reply-To field.
      # RFC 3261 Section 20.21: enumerates the Call-IDs that this call references or returns.
      # Value is a comma-separated list of Call-ID strings.
      # Value is stored as-is (not parsed further).
      class InReplyToHeader < GenericHeader
        # @param v [String, nil] raw header value (e.g., "70710@saturn.bell-tel.com, 17320@saturn.bell-tel.com")
        # @return [ParsedValue] wrapping the raw value string, or nil
        def self.parse_value(v, _options = {})
          ParsedValue.new(v) if v
        end

        # @return [String] "In-Reply-To"
        def default_name
          "In-Reply-To"
        end
      end

      # Header for the MIME-Version field.
      # RFC 3261 Section 20.24: indicates what version of the MIME protocol was used to construct the message.
      # Value is stored as-is (not parsed further).
      class MIMEVersionHeader < GenericHeader
        # @param v [String, nil] raw header value (e.g., "1.0")
        # @return [ParsedValue] wrapping the raw value string, or nil
        def self.parse_value(v, _options = {})
          ParsedValue.new(v) if v
        end

        # @return [String] "MIME-Version"
        def default_name
          "MIME-Version"
        end
      end

      # Header for the Organization field.
      # RFC 3261 Section 20.25: conveys the name of the organization to which the entity issuing the request belongs.
      # Value is free-form text stored as-is (not parsed further).
      class OrganizationHeader < GenericHeader
        # @param v [String, nil] raw header value (e.g., "Boxes by Bob")
        # @return [ParsedValue] wrapping the raw value string, or nil
        def self.parse_value(v, _options = {})
          ParsedValue.new(v) if v
        end

        # @return [String] "Organization"
        def default_name
          "Organization"
        end
      end

      # Header for the Priority field.
      # RFC 3261 Section 20.26: indicates the urgency of the request as perceived by the client.
      # Common values: "emergency", "urgent", "normal", "non-urgent".
      # Value is stored as-is (not parsed further).
      class PriorityHeader < GenericHeader
        # @param v [String, nil] raw header value (e.g., "urgent")
        # @return [ParsedValue] wrapping the raw value string, or nil
        def self.parse_value(v, _options = {})
          ParsedValue.new(v) if v
        end

        # @return [String] "Priority"
        def default_name
          "Priority"
        end
      end

      # Header for the Timestamp field.
      # RFC 3261 Section 20.38: describes when the UAC sent the request to the UAS.
      # Value is a decimal timestamp with an optional delay component.
      # Value is stored as-is (not parsed further).
      class TimestampHeader < GenericHeader
        # @param v [String, nil] raw header value (e.g., "54")
        # @return [ParsedValue] wrapping the raw value string, or nil
        def self.parse_value(v, _options = {})
          ParsedValue.new(v) if v
        end

        # @return [String] "Timestamp"
        def default_name
          "Timestamp"
        end
      end

      # Header for the Authentication-Info field.
      # RFC 3261 Section 20.6: used by the server to communicate information in the authentication scheme.
      # Value is stored as-is (not parsed further).
      class AuthenticationInfoHeader < GenericHeader
        # @param v [String, nil] raw header value
        # @return [ParsedValue] wrapping the raw value string, or nil
        def self.parse_value(v, _options = {})
          ParsedValue.new(v) if v
        end

        # @return [String] "Authentication-Info"
        def default_name
          "Authentication-Info"
        end
      end

      # Header for the Content-Disposition field.
      # RFC 3261 Section 20.11: describes how the message body or, for multipart messages, a message body part is to be interpreted by the UAC or UAS.
      # Value is stored as-is (not parsed further).
      class ContentDispositionHeader < GenericHeader
        # @param v [String, nil] raw header value (e.g., "session", "render")
        # @return [ParsedValue] wrapping the raw value string, or nil
        def self.parse_value(v, _options = {})
          ParsedValue.new(v) if v
        end

        # @return [String] "Content-Disposition"
        def default_name
          "Content-Disposition"
        end
      end

      # Header for the Content-Language field.
      # RFC 3261 Section 20.13: used to indicate the language of the message body.
      # Value is a comma-separated list of language tags (RFC 3066).
      # Value is stored as-is (not parsed further).
      class ContentLanguageHeader < GenericHeader
        # @param v [String, nil] raw header value (e.g., "en", "fr-CA")
        # @return [ParsedValue] wrapping the raw value string, or nil
        def self.parse_value(v, _options = {})
          ParsedValue.new(v) if v
        end

        # @return [String] "Content-Language"
        def default_name
          "Content-Language"
        end
      end

      # Header for the Allow-Events field.
      # RFC 3265 Section 7.2.2: lists the SIP event packages the UA supports.
      # Value is a comma-separated list of event package names (e.g., "refer,hold,talk").
      class AllowEventsHeader < GenericHeader
        # @param v [String, nil] raw header value (comma-separated event package names)
        # @return [ParsedValue] wrapping an Array of event name strings, or nil
        def self.parse_value(v, _options = {})
          ParsedValue.new(Header.tokenize_comma_separated(v)) if v
        end

        # @return [String] "Allow-Events"
        def default_name
          "Allow-Events"
        end

        # @return [String] "u" (RFC 3265 Section 7.2.2, compact form)
        def compact_name
          "u"
        end
      end

      # Header for the Session-Expires field.
      # RFC 4028 Section 4: specifies the session interval for the session timer
      # extension. The value is a delta-time in seconds with an optional
      # ;refresher parameter indicating which party should send the re-INVITE.
      #
      # @example
      #   Header.parse_line("Session-Expires: 1800;refresher=uac").parsed_value.object
      #   # => { "expires" => 1800, "params" => { "refresher" => "uac" } }
      class SessionExpiresHeader < GenericHeader
        # Matches the numeric delta-time at the start of the value.
        # RFC 4028 Section 4: Session-Expires = delta-seconds *(SEMI se-params)
        SESSION_EXPIRES_REGEXP = /\A(\d+)/

        # @param v [String, nil] raw header value (e.g., "1800;refresher=uac")
        # @return [ParsedValue] wrapping a Hash with "expires" (Integer) and "params" (Hash),
        #   or wrapping the raw string when the format is not recognized
        def self.parse_value(v, _options = {})
          return unless v

          m = v.to_s.strip.match(SESSION_EXPIRES_REGEXP)
          return ParsedValue.new(v) unless m

          params = {}
          v.to_s.scan(/;\s*([^=;\s]+)(?:\s*=\s*([^;\s]*))?/) { |k, val| params[k] = val }

          ParsedValue.new({ "expires" => m[1].to_i, "params" => params })
        end

        # @return [String] "Session-Expires"
        def default_name
          "Session-Expires"
        end

        # @return [String] "x" (RFC 4028 Section 4, compact form)
        def compact_name
          "x"
        end
      end

      # Header for the RSeq field.
      # RFC 3262 Section 5: carries the sequence number of a reliable provisional
      # response. The UAS places a strictly increasing 32-bit unsigned integer into
      # this header when sending a 1xx response with Require: 100rel.
      #
      # @example
      #   Header.parse_line("RSeq: 988789").parsed_value.object
      #   # => 988789
      class RSeqHeader < GenericHeader
        # Matches a positive non-zero integer (RFC 3262 Section 5: 1*DIGIT, non-zero).
        RSEQ_REGEXP = /\A([1-9]\d*)\z/

        # @param v [String, nil] raw header value (a single non-zero integer)
        # @return [ParsedValue] wrapping the Integer value, or wrapping the raw string
        def self.parse_value(v, _options = {})
          return unless v

          m = v.to_s.strip.match(RSEQ_REGEXP)
          return ParsedValue.new(v) unless m

          ParsedValue.new(m[1].to_i)
        end

        # @return [String] "RSeq"
        def default_name
          "RSeq"
        end
      end

      # Header for the RAck field.
      # RFC 3262 Section 5: sent in a PRACK request to acknowledge a reliable
      # provisional response. The value is "rseq cseq method" where rseq is the
      # value from the RSeq header of the response being acknowledged, cseq is the
      # CSeq number of the original request, and method is that request's method.
      #
      # @example
      #   Header.parse_line("RAck: 988789 1 INVITE").parsed_value.object
      #   # => { "rseq" => 988789, "cseq" => 1, "method" => "INVITE" }
      class RAckHeader < GenericHeader
        # Matches "rseq cseq method" per RFC 3262 Section 7.2.
        RACK_REGEXP = /\A([1-9]\d*)\s+(\d+)\s+(\S+)\z/

        # @param v [String, nil] raw header value (e.g., "988789 1 INVITE")
        # @return [ParsedValue] wrapping a Hash with "rseq", "cseq", "method" keys,
        #   or wrapping the raw string when the format is not recognized
        def self.parse_value(v, _options = {})
          return unless v

          m = v.to_s.strip.match(RACK_REGEXP)
          return ParsedValue.new(v) unless m

          ParsedValue.new({ "rseq" => m[1].to_i, "cseq" => m[2].to_i, "method" => m[3] })
        end

        # @return [String] "RAck"
        def default_name
          "RAck"
        end
      end

      # Header for the Min-SE field.
      # RFC 4028 Section 4: specifies the minimum value for the Session-Expires header
      # that the UA is willing to accept. Like Session-Expires, the value is a
      # delta-time in seconds with optional parameters.
      #
      # @example
      #   Header.parse_line("Min-SE: 90").parsed_value.object
      #   # => { "expires" => 90, "params" => {} }
      class MinSEHeader < GenericHeader
        # Matches the numeric delta-time at the start of the value.
        MIN_SE_REGEXP = /\A(\d+)/

        # @param v [String, nil] raw header value (e.g., "90")
        # @return [ParsedValue] wrapping a Hash with "expires" (Integer) and "params" (Hash),
        #   or wrapping the raw string when the format is not recognized
        def self.parse_value(v, _options = {})
          return unless v

          m = v.to_s.strip.match(MIN_SE_REGEXP)
          return ParsedValue.new(v) unless m

          params = {}
          v.to_s.scan(/;\s*([^=;\s]+)(?:\s*=\s*([^;\s]*))?/) { |k, val| params[k] = val }

          ParsedValue.new({ "expires" => m[1].to_i, "params" => params })
        end

        # @return [String] "Min-SE"
        def default_name
          "Min-SE"
        end
      end

      # Header for the Reason field.
      # RFC 3326 Section 2: carries reason information for BYE and CANCEL. Multiple values allowed.
      class ReasonHeader < GenericHeader
        # @param v [String, nil] raw header value (comma-separated reason entries)
        # @return [ParsedValue] wrapping an Array of Hash values, or nil
        def self.parse_value(v, _options = {})
          return unless v

          reasons = Header.split_header_values(v).collect do |entry|
            segments = entry.to_s.split(/\s*;\s*/)
            reason = { "protocol" => segments.shift.to_s.strip }

            segments.each do |segment|
              key, raw = segment.split("=", 2)
              next if key.nil? || key.strip.empty?

              case key.strip.downcase
              when "cause"
                reason["cause"] = raw.to_i unless raw.nil? || raw.strip.empty?
              when "text"
                text = raw.to_s.strip
                text = text[1..-2] if text.start_with?("\"") && text.end_with?("\"")
                reason["text"] = text
              end
            end

            reason
          end

          ParsedValue.new(reasons)
        end

        # @return [String] "Reason"
        def default_name
          "Reason"
        end
      end

      # Header for the Privacy field.
      # RFC 3323 Section 4.2: list of privacy-type tokens.
      class PrivacyHeader < GenericHeader
        # RFC 3323 Section 4.2: priv-values are ";"-separated, not ",". A comma is
        # tolerated as a sender error.
        #
        # @param v [String, nil] raw header value (e.g., "id;critical")
        # @return [ParsedValue] wrapping an Array of token strings, or nil
        def self.parse_value(v, _options = {})
          ParsedValue.new(Header.tokenize_privacy_values(v)) if v
        end

        # @return [String] "Privacy"
        def default_name
          "Privacy"
        end
      end

      # Header for the Replaces field.
      # RFC 3891 Section 3: identifies the dialog to be replaced. Used for attended transfer and call pickup.
      class ReplacesHeader < GenericHeader
        # @param v [String, nil] raw header value (e.g., "call-id;to-tag=a;from-tag=b;early-only")
        # @return [ParsedValue] wrapping a Hash with dialog replacement data, or nil
        def self.parse_value(v, _options = {})
          return unless v

          segments = v.to_s.split(/\s*;\s*/)
          parsed = {
            "call_id" => segments.shift.to_s.strip,
            "to_tag" => nil,
            "from_tag" => nil,
            "early_only" => false
          }

          segments.each do |segment|
            key, raw = segment.split("=", 2)
            next if key.nil? || key.strip.empty?

            case key.strip.downcase
            when "to-tag"
              parsed["to_tag"] = raw.to_s.strip
            when "from-tag"
              parsed["from_tag"] = raw.to_s.strip
            when "early-only"
              parsed["early_only"] = true
            end
          end

          ParsedValue.new(parsed)
        end

        # @return [String] "Replaces"
        def default_name
          "Replaces"
        end
      end

      # Header for the History-Info field.
      # RFC 7044 Section 4: request history information for call forking.
      class HistoryInfoHeader < GenericHeader
        # @param v [String, nil] raw header value (comma-separated history entries)
        # @return [ParsedValue] wrapping an Array of raw entry strings, or nil
        def self.parse_value(v, _options = {})
          ParsedValue.new(Header.split_header_values(v)) if v
        end

        # @return [String] "History-Info"
        def default_name
          "History-Info"
        end
      end

      # Header for the Diversion field.
      # RFC 5806 Section 2: indicates call diversion. Widely deployed on PBX trunks.
      class DiversionHeader < GenericHeader
        # @param v [String, nil] raw header value (comma-separated diversion entries)
        # @return [ParsedValue] wrapping an Array of raw entry strings, or nil
        def self.parse_value(v, _options = {})
          ParsedValue.new(Header.split_header_values(v)) if v
        end

        # @return [String] "Diversion"
        def default_name
          "Diversion"
        end
      end

      # Header for the P-Early-Media field.
      # RFC 5009 Section 9: early media authorization parameters.
      class PEarlyMediaHeader < GenericHeader
        # RFC 5009 Section 9:
        #   P-Early-Media = "P-Early-Media" HCOLON [ em-param *(COMMA em-param) ]
        #   em-param = "sendrecv" / "sendonly" / "recvonly" / "inactive"
        #              / "gated" / "supported" / token
        #
        # Tokens are lowercased and kept in order. Unrecognized parameters stay in
        # the list; Message::EarlyMediaHelper discards them per RFC 5009 Section 8.
        #
        # @param v [String, nil] raw header value (e.g., "sendonly,recvonly")
        # @return [ParsedValue] wrapping an Array of lowercase parameter tokens, or nil
        def self.parse_value(v, _options = {})
          return if v.nil?

          ParsedValue.new(Header.tokenize_comma_separated(v).map(&:downcase))
        end

        # @return [String] "P-Early-Media"
        def default_name
          "P-Early-Media"
        end
      end

      # Header for the Refer-Sub field.
      # RFC 4488 Section 2: suppresses the implicit NOTIFY subscription on REFER when false.
      class ReferSubHeader < GenericHeader
        # @param v [String, nil] raw header value ("true" or "false", optionally with params)
        # @return [ParsedValue] wrapping a Boolean value, or nil
        def self.parse_value(v, _options = {})
          return unless v

          token = v.to_s.split(";", 2).first.to_s.strip.downcase
          ParsedValue.new(token == "true")
        end

        # @return [String] "Refer-Sub"
        def default_name
          "Refer-Sub"
        end
      end

      # Header for the Event field.
      # RFC 6665 Section 8.1.1: identifies the event package for SUBSCRIBE/NOTIFY. Compact form: "o".
      class EventHeader < GenericHeader
        # @param v [String, nil] raw header value (e.g., "presence;id=abc")
        # @return [ParsedValue] wrapping a Hash with "event_type" and "params", or nil
        def self.parse_value(v, _options = {})
          return unless v

          segments = v.to_s.split(/\s*;\s*/)
          params = {}

          segments[1..-1].to_a.each do |segment|
            key, raw = segment.split("=", 2)
            next if key.nil? || key.strip.empty?

            value = raw.to_s.strip
            value = value[1..-2] if value.start_with?("\"") && value.end_with?("\"")
            params[key.strip.downcase] = value
          end

          ParsedValue.new({ "event_type" => segments.first.to_s.strip, "params" => params })
        end

        # @return [String] "Event"
        def default_name
          "Event"
        end

        # @return [String] "o" (RFC 6665 Section 8.1.1, compact form)
        def compact_name
          "o"
        end
      end

      # Header for the Subscription-State field.
      # RFC 6665 Section 8.3.1: conveys the state of a subscription in NOTIFY requests.
      class SubscriptionStateHeader < GenericHeader
        # @param v [String, nil] raw header value (e.g., "active;expires=300")
        # @return [ParsedValue] wrapping a Hash with subscription state data, or nil
        def self.parse_value(v, _options = {})
          return unless v

          segments = v.to_s.split(/\s*;\s*/)
          parsed = {
            "state" => segments.shift.to_s.strip,
            "reason" => nil,
            "expires" => nil,
            "retry_after" => nil,
            "params" => {}
          }

          segments.each do |segment|
            key, raw = segment.split("=", 2)
            next if key.nil? || key.strip.empty?

            normalized_key = key.strip.downcase
            value = raw.to_s.strip
            value = value[1..-2] if value.start_with?("\"") && value.end_with?("\"")
            parsed["params"][normalized_key] = value

            case normalized_key
            when "reason"
              parsed["reason"] = value
            when "expires"
              parsed["expires"] = value.to_i unless value.empty?
            when "retry-after"
              parsed["retry_after"] = value.to_i unless value.empty?
            end
          end

          ParsedValue.new(parsed)
        end

        # @return [String] "Subscription-State"
        def default_name
          "Subscription-State"
        end
      end

      # Header for the SIP-ETag field.
      # RFC 3903 Section 4.6: event state entity-tag for PUBLISH.
      class SIPETagHeader < GenericHeader
        # @param v [String, nil] raw header value
        # @return [ParsedValue] wrapping the stripped entity-tag string, or nil
        def self.parse_value(v, _options = {})
          ParsedValue.new(v.to_s.strip) if v
        end

        # @return [String] "SIP-ETag"
        def default_name
          "SIP-ETag"
        end
      end

      # Header for the SIP-If-Match field.
      # RFC 3903 Section 4.6: conditional update guard for PUBLISH. Matches a SIP-ETag.
      class SIPIfMatchHeader < GenericHeader
        # @param v [String, nil] raw header value
        # @return [ParsedValue] wrapping the stripped entity-tag string, or nil
        def self.parse_value(v, _options = {})
          ParsedValue.new(v.to_s.strip) if v
        end

        # @return [String] "SIP-If-Match"
        def default_name
          "SIP-If-Match"
        end
      end

      # Mapping of lowercase standard SIP header names to their header classes.
      # Used by {.parse_line} to select the appropriate class for each header.
      # @return [HashWithIndifferentAccess{String => Class}]
      # Header for the Path field.
      # RFC 3327 Section 4: records proxies that must be traversed by requests
      # sent toward the registering user agent. Comma-separated URI list.
      class PathHeader < GenericHeader
        # @param v [String, nil] raw header value (may be comma-separated)
        # @return [ParsedValue] wrapping an Array of URI strings, or nil
        def self.parse_value(v, _options = {})
          return unless v

          ParsedValue.new(Header.split_header_values(v).collect { |entry| Header.split_entry_params(entry).first })
        end

        # @return [String] "Path"
        def default_name
          "Path"
        end
      end

      # Header for the Service-Route field.
      # RFC 3608 Section 5: route set returned by a registrar for the UA to use
      # on subsequent requests. Comma-separated URI list.
      class ServiceRouteHeader < GenericHeader
        # @param v [String, nil] raw header value (may be comma-separated)
        # @return [ParsedValue] wrapping an Array of URI strings, or nil
        def self.parse_value(v, _options = {})
          return unless v

          ParsedValue.new(Header.split_header_values(v).collect { |entry| Header.split_entry_params(entry).first })
        end

        # @return [String] "Service-Route"
        def default_name
          "Service-Route"
        end
      end

      # Header for the Accept-Contact field.
      # RFC 3841 Section 9.2: caller preferences expressing which contacts the
      # request should be routed to, as a URI plus feature tag parameters.
      class AcceptContactHeader < GenericHeader
        # @param v [String, nil] raw header value (may be comma-separated)
        # @return [ParsedValue] wrapping an Array of Hashes with "uri" and "params", or nil
        def self.parse_value(v, _options = {})
          return unless v

          ParsedValue.new(Header.split_header_values(v).collect do |entry|
            uri, params = Header.split_entry_params(entry)

            { "uri" => uri, "params" => params }
          end)
        end

        # @return [String] "Accept-Contact"
        def default_name
          "Accept-Contact"
        end
      end

      # Header for the Reject-Contact field.
      # RFC 3841 Section 9.2: caller preferences naming contacts the request
      # must not be routed to, as a URI plus feature tag parameters.
      class RejectContactHeader < GenericHeader
        # @param v [String, nil] raw header value (may be comma-separated)
        # @return [ParsedValue] wrapping an Array of Hashes with "uri" and "params", or nil
        def self.parse_value(v, _options = {})
          return unless v

          ParsedValue.new(Header.split_header_values(v).collect do |entry|
            uri, params = Header.split_entry_params(entry)

            { "uri" => uri, "params" => params }
          end)
        end

        # @return [String] "Reject-Contact"
        def default_name
          "Reject-Contact"
        end
      end

      # Header for the Request-Disposition field.
      # RFC 3841 Section 9.1: space-separated directives telling a proxy how to
      # handle the request (proxy, redirect, fork, parallel, queue).
      class RequestDispositionHeader < GenericHeader
        # @param v [String, nil] raw header value (e.g., "proxy fork sequential")
        # @return [ParsedValue] wrapping an Array of directive strings, or nil
        def self.parse_value(v, _options = {})
          return unless v

          ParsedValue.new(v.to_s.split(/[\s,]+/).collect(&:strip).reject(&:empty?))
        end

        # @return [String] "Request-Disposition"
        def default_name
          "Request-Disposition"
        end
      end

      # Header for the Resource-Priority field.
      # RFC 4412 Section 3.1: comma-separated "namespace.priority" tokens
      # requesting prioritized treatment for the request.
      class ResourcePriorityHeader < GenericHeader
        # @param v [String, nil] raw header value (e.g., "emergency.1, routine.4")
        # @return [ParsedValue] wrapping an Array of token strings, or nil
        def self.parse_value(v, _options = {})
          ParsedValue.new(Header.tokenize_comma_separated(v)) if v
        end

        # @return [String] "Resource-Priority"
        def default_name
          "Resource-Priority"
        end
      end

      # Base class for the RFC 3329 security agreement headers.
      # RFC 3329 Section 2.2: each entry is a security mechanism name followed
      # by optional parameters such as "q", "alg", or "digest-algorithm".
      class SecurityMechanismHeader < GenericHeader
        # @param v [String, nil] raw header value (may be comma-separated)
        # @return [ParsedValue] wrapping an Array of Hashes with "mechanism" and "params", or nil
        def self.parse_value(v, _options = {})
          return unless v

          ParsedValue.new(Header.split_header_values(v).collect do |entry|
            mechanism, params = Header.split_entry_params(entry)

            { "mechanism" => mechanism, "params" => params }
          end)
        end
      end

      # Header for the Security-Client field.
      # RFC 3329 Section 2.3.1: mechanisms the client supports.
      class SecurityClientHeader < SecurityMechanismHeader
        # @return [String] "Security-Client"
        def default_name
          "Security-Client"
        end
      end

      # Header for the Security-Server field.
      # RFC 3329 Section 2.3.1: mechanisms the server supports, sent in a 494 or 421.
      class SecurityServerHeader < SecurityMechanismHeader
        # @return [String] "Security-Server"
        def default_name
          "Security-Server"
        end
      end

      # Header for the Security-Verify field.
      # RFC 3329 Section 2.3.1: client echo of the server list, used to detect
      # a bid-down attack on the negotiated mechanism.
      class SecurityVerifyHeader < SecurityMechanismHeader
        # @return [String] "Security-Verify"
        def default_name
          "Security-Verify"
        end
      end

      STANDARD_FORMAT = {
        "to" => ToHeader,
        "from" => FromHeader,
        "contact" => ContactHeader,
        "path" => PathHeader,
        "service-route" => ServiceRouteHeader,
        "accept-contact" => AcceptContactHeader,
        "reject-contact" => RejectContactHeader,
        "request-disposition" => RequestDispositionHeader,
        "resource-priority" => ResourcePriorityHeader,
        "security-client" => SecurityClientHeader,
        "security-server" => SecurityServerHeader,
        "security-verify" => SecurityVerifyHeader,
        "route" => RouteHeader,
        "record-route" => RecordRouteHeader,
        "cseq" => CSeqHeader,
        "refer-to" => ReferToHeader,
        "via" => ViaHeader,
        "call-id" => CallIDHeader,
        "p-asserted-identity" => PAssertedIdentityHeader,
        "p-charge-info" => PChargeInfoHeader,
        "p-early-media" => PEarlyMediaHeader,
        "p-preferred-identity" => PPreferredIdentityHeader,
        "max-forwards" => MaxForwardsHeader,
        "content-length" => ContentLengthHeader,
        "content-type" => ContentTypeHeader,
        "content-encoding" => ContentEncodingHeader,
        "allow" => AllowHeader,
        "accept" => AcceptHeader,
        "accept-encoding" => AcceptEncodingHeader,
        "accept-language" => AcceptLanguageHeader,
        "expires" => ExpiresHeader,
        "min-expires" => MinExpiresHeader,
        "date" => DateHeader,
        "require" => RequireHeader,
        "proxy-require" => ProxyRequireHeader,
        "unsupported" => UnsupportedHeader,
        "supported" => SupportedHeader,
        "subject" => SubjectHeader,
        "user-agent" => UserAgentHeader,
        "server" => ServerHeader,
        "warning" => WarningHeader,
        "reply-to" => ReplyToHeader,
        "retry-after" => RetryAfterHeader,
        "www-authenticate" => WWWAuthenticateHeader,
        "authorization" => AuthorizationHeader,
        "proxy-authenticate" => ProxyAuthenticateHeader,
        "proxy-authorization" => ProxyAuthorizationHeader,
        "identity" => IdentityHeader,
        "alert-info" => AlertInfoHeader,
        "call-info" => CallInfoHeader,
        "error-info" => ErrorInfoHeader,
        "in-reply-to" => InReplyToHeader,
        "mime-version" => MIMEVersionHeader,
        "organization" => OrganizationHeader,
        "priority" => PriorityHeader,
        "timestamp" => TimestampHeader,
        "authentication-info" => AuthenticationInfoHeader,
        "content-disposition" => ContentDispositionHeader,
        "content-language" => ContentLanguageHeader,
        "allow-events" => AllowEventsHeader,
        "session-expires" => SessionExpiresHeader,
        "rseq" => RSeqHeader,
        "rack" => RAckHeader,
        "min-se" => MinSEHeader,
        "reason" => ReasonHeader,
        "privacy" => PrivacyHeader,
        "replaces" => ReplacesHeader,
        "history-info" => HistoryInfoHeader,
        "diversion" => DiversionHeader,
        "refer-sub" => ReferSubHeader,
        "event" => EventHeader,
        "subscription-state" => SubscriptionStateHeader,
        "sip-etag" => SIPETagHeader,
        "sip-if-match" => SIPIfMatchHeader
      }.with_indifferent_access

      # Mapping of single-letter compact SIP header names to their header classes.
      # RFC 3261 Section 20: compact forms are "v", "f", "t", "m", "i", "c", "l", "e", "k", "s".
      # @return [HashWithIndifferentAccess{String => Class}]
      COMPACT_FORMAT = {
        "i" => CallIDHeader,
        "m" => ContactHeader,
        "l" => ContentLengthHeader,
        "c" => ContentTypeHeader,
        "e" => ContentEncodingHeader,
        "f" => FromHeader,
        "s" => SubjectHeader,
        "k" => SupportedHeader,
        "t" => ToHeader,
        "u" => AllowEventsHeader,
        "v" => ViaHeader,
        "x" => SessionExpiresHeader,
        "o" => EventHeader
      }.with_indifferent_access

      # Parses a single raw header line into the appropriate header object.
      # Selects the class from {STANDARD_FORMAT} or {COMPACT_FORMAT} based on the
      # header name; falls back to {GenericHeader} for unrecognized names.
      # Returns nil for blank or malformed lines.
      #
      # RFC 3261 Section 7.3: Header fields follow the format "field-name : field-value".
      # RFC 3261 Section 7.3.3: Header field names are case-insensitive.
      # RFC 3261 Section 20: Compact forms map to their canonical equivalents.
      #
      # RFC 3261 Section 7.3: a header field is one line, so text carrying a line
      # break is not a header and is refused instead of being turned into one.
      #
      # @param line [String, nil] raw header line (e.g., "Via: SIP/2.0/UDP host;branch=z9hG4bK77ef")
      # @param options [Hash] parsing options
      # @option options [Integer] :line_number position of this line in the raw message
      # @return [GenericHeader, nil] parsed header object, or nil for blank/malformed input
      # @raise [ArgumentError] when +line+ contains a line break
      def parse_line(line, options = {})
        options = options.with_indifferent_access

        line_number = options[:line_number]
        text = line.to_s
        if text.include?("\r") || text.include?("\n")
          raise ArgumentError, "header line must not contain a line break"
        end

        m = line.match LINE_MATCH_REGEXP if line

        return if !m || m[1].blank?

        key = m[1]
        value = m[2]
        klass = STANDARD_FORMAT[key.downcase] || COMPACT_FORMAT[key.downcase]

        if klass
          klass.send :new, key, value, nil, line_number: line_number
        else
          GenericHeader.new key, value, nil, line_number: line_number
        end
      end

      # Sorts an array of header objects by their original line numbers.
      # Required to preserve header ordering as mandated by RFC 3261 Section 12.2
      # (in-dialog requests must preserve header ordering for proper processing).
      #
      # @param headers [Array<GenericHeader>] header objects to sort in place
      # @return [Array<GenericHeader>] the same array, sorted by ascending line_number
      def order_by_line_number(headers)
        headers.sort! { |x, y| x.line_number <=> y.line_number }
      end

      # Returns the canonical header field name for a header name or key.
      #
      # RFC 3261 Section 7.3.3: header field names are case-insensitive, and
      # Section 20: the compact forms mean the same field as their long names.
      # A name this registry does not know comes back downcased.
      #
      # @param key [String, Symbol, nil] header field name, long or compact form
      # @return [String, nil] lowercase canonical name, nil when +key+ is nil
      def canonical_name(key)
        return if key.nil?

        name = key.to_s.downcase
        klass = STANDARD_FORMAT[name] || COMPACT_FORMAT[name]
        klass ? klass.new(name).default_name.downcase : name
      end
    end
  end
end
