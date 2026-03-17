module RSIP
  module Message
    module Header
      extend self

      LINE_MATCH_REGEXP = /^(\S*?)\s*:\s*([\s\S]*)$/
      NUMERIC_HEADER_REGEXP = /^\d+$/.freeze
      NUMERIC_HEADER_REGEXP = /^\d+$/.freeze

      def tokenize_comma_separated(value)
        value.to_s.split(/\s*,\s*/).reject { |token| token.nil? || token.empty? }
      end

      class ToHeader < GenericHeader
        def self.parse_value(v, _options = {})
          ParsedValue.new Parser.parse_address_of_record(v)
        end

        def default_name
          'To'
        end

        def compact_name
          't'
        end
      end

      class FromHeader < GenericHeader
        def self.parse_value(v, _options = {})
          ParsedValue.new Parser.parse_address_of_record(v)
        end

        def default_name
          'From'
        end

        def compact_name
          'f'
        end
      end

      class ContactHeader < GenericHeader
        def self.parse_value(v, _options = {})
          ParsedValue.new(v.split(/\s*,\s*/).collect { |d| Parser.parse_address_of_record(d) }) if v
        end

        def default_name
          'Contact'
        end

        def compact_name
          'm'
        end
      end

      class RouteHeader < GenericHeader
        def self.parse_value(v, _options = {})
          ParsedValue.new(v.split(/\s*,\s*/).collect { |d| Parser.parse_address_of_record(d) }) if v
        end

        def default_name
          'Route'
        end
      end

      class RecordRouteHeader < GenericHeader
        def self.parse_value(v, _options = {})
          ParsedValue.new(v.split(/\s*,\s*/).collect { |d| Parser.parse_address_of_record(d) }) if v
        end

        def default_name
          'Record-Route'
        end
      end

      class CSeqHeader < GenericHeader
        def self.parse_value(v, _options = {})
          m = v.match(/(\d+)\s*(\S+)/) if v

          return unless m

          ParsedValue.new({ 'seq' => (m[1].to_i if m[1]), 'method' => m[2] })
        end

        def default_name
          'CSeq'
        end
      end

      class ReferToHeader < GenericHeader
        def self.parse_value(v, _options = {})
          ParsedValue.new Parser.parse_address_of_record(v)
        end

        def default_name
          'Refer-To'
        end
      end

      class ViaHeader < GenericHeader
        # Matches the base Via transport line: SIP/version/protocol host[:port]
        VIA_BASE_REGEXP = %r{SIP\s*/\s*(\d+\.\d+)\s*/\s*(\S+)\s+([^\s;:]+)(?:\s*:\s*(\d+))?}
        # Matches each ;key or ;key=value parameter segment after the host:port
        VIA_PARAM_REGEXP = /;([^;=\s]+)(?:=([^;]*))?/

        def self.parse_value(v, _options = {})
          m = v.match(VIA_BASE_REGEXP) if v

          return unless m

          params = {}
          v[m.end(0)..].scan(VIA_PARAM_REGEXP).each do |k, val|
            params[k.strip] = val.to_s.strip
          end

          ParsedValue.new({ 'version' => m[1], 'protocol' => m[2], 'host' => m[3],
                            'port' => (m[4].to_i unless m[4].nil? || m[4].empty?),
                            'params' => params })
        end

        def default_name
          'Via'
        end

        def compact_name
          'v'
        end
      end

      class CallIDHeader < GenericHeader
        def default_name
          'Call-ID'
        end

        def compact_name
          'i'
        end
      end

      class PAssertedIdentityHeader < GenericHeader
        def self.parse_value(v, _options = {})
          ParsedValue.new Parser.parse_address_of_record(v)
        end

        def default_name
          'P-Asserted-Identity'
        end
      end

      class PChargeInfoHeader < GenericHeader
        def self.parse_value(v, _options = {})
          ParsedValue.new Parser.parse_address_of_record(v)
        end

        def default_name
          'P-Charge-Info'
        end
      end

      class PPreferredIdentityHeader < GenericHeader
        def self.parse_value(v, _options = {})
          ParsedValue.new Parser.parse_address_of_record(v)
        end

        def default_name
          'P-Preferred-Identity'
        end
      end

      class MaxForwardsHeader < GenericHeader
        def default_name
          'Max-Forwards'
        end
      end

      class ContentTypeHeader < GenericHeader
        def default_name
          'Content-Type'
        end

        def compact_name
          'c'
        end
      end

      class ContentLengthHeader < GenericHeader
        def default_name
          'Content-Length'
        end

        def compact_name
          'l'
        end
      end

      class SupportedHeader < GenericHeader
        def self.parse_value(v, _options = {})
          ParsedValue.new(Header.tokenize_comma_separated(v)) if v
        end

        def default_name
          'Supported'
        end

        def compact_name
          'k'
        end
      end

      class AllowHeader < GenericHeader
        def self.parse_value(v, _options = {})
          ParsedValue.new(Header.tokenize_comma_separated(v)) if v
        end

        def default_name
          'Allow'
        end
      end

      class AcceptHeader < GenericHeader
        def self.parse_value(v, _options = {})
          ParsedValue.new(Header.tokenize_comma_separated(v)) if v
        end

        def default_name
          'Accept'
        end
      end

      class AcceptEncodingHeader < GenericHeader
        def self.parse_value(v, _options = {})
          ParsedValue.new(Header.tokenize_comma_separated(v)) if v
        end

        def default_name
          'Accept-Encoding'
        end
      end

      class AcceptLanguageHeader < GenericHeader
        def self.parse_value(v, _options = {})
          ParsedValue.new(Header.tokenize_comma_separated(v)) if v
        end

        def default_name
          'Accept-Language'
        end
      end

      class ExpiresHeader < GenericHeader
        def self.parse_value(v, _options = {})
          ParsedValue.new(v.to_i) if v
        end

        def default_name
          'Expires'
        end
      end

      class DateHeader < GenericHeader
        def default_name
          'Date'
        end
      end

      class RequireHeader < GenericHeader
        def self.parse_value(v, _options = {})
          ParsedValue.new(Header.tokenize_comma_separated(v)) if v
        end

        def default_name
          'Require'
        end
      end

      class ProxyRequireHeader < GenericHeader
        def self.parse_value(v, _options = {})
          ParsedValue.new(Header.tokenize_comma_separated(v)) if v
        end

        def default_name
          'Proxy-Require'
        end
      end

      class UnsupportedHeader < GenericHeader
        def self.parse_value(v, _options = {})
          ParsedValue.new(Header.tokenize_comma_separated(v)) if v
        end

        def default_name
          'Unsupported'
        end
      end

      class UserAgentHeader < GenericHeader
        def default_name
          'User-Agent'
        end
      end

      class ServerHeader < GenericHeader
        def default_name
          'Server'
        end
      end

      class WarningHeader < GenericHeader
        def self.parse_value(v, _options = {})
          m = v.to_s.match(/^(\d{3})\s+(\S+)\s+"([^"]+)"\s*$/)

          if m
            ParsedValue.new({ 'code' => m[1].to_i, 'agent' => m[2], 'text' => m[3] })
          elsif v
            ParsedValue.new(v)
          end
        end

        def default_name
          'Warning'
        end
      end

      class SubjectHeader < GenericHeader
        def default_name
          'Subject'
        end

        def compact_name
          's'
        end
      end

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

        def default_name
          'Min-Expires'
        end
      end

      class ContentEncodingHeader < GenericHeader
        def self.parse_value(v, _options = {})
          ParsedValue.new(Header.tokenize_comma_separated(v)) if v
        end

        def default_name
          'Content-Encoding'
        end

        def compact_name
          'e'
        end
      end

      class ReplyToHeader < GenericHeader
        def self.parse_value(v, _options = {})
          ParsedValue.new Parser.parse_address_of_record(v)
        end

        def default_name
          'Reply-To'
        end
      end

      class RetryAfterHeader < GenericHeader
        def self.parse_value(v, _options = {})
          ParsedValue.new(v.to_i) if v
        end

        def default_name
          'Retry-After'
        end
      end

      class WWWAuthenticateHeader < GenericHeader
        def default_name
          'WWW-Authenticate'
        end
      end

      class AuthorizationHeader < GenericHeader
        def default_name
          'Authorization'
        end
      end

      class ProxyAuthenticateHeader < GenericHeader
        def default_name
          'Proxy-Authenticate'
        end
      end

      class ProxyAuthorizationHeader < GenericHeader
        def default_name
          'Proxy-Authorization'
        end
      end

      class ContentEncodingHeader < GenericHeader
        def self.parse_value(v, _options = {})
          ParsedValue.new(Header.tokenize_comma_separated(v)) if v
        end

        def default_name
          'Content-Encoding'
        end

        def compact_name
          'e'
        end
      end

      class ReplyToHeader < GenericHeader
        def self.parse_value(v, _options = {})
          ParsedValue.new Parser.parse_address_of_record(v)
        end

        def default_name
          'Reply-To'
        end
      end

      class RetryAfterHeader < GenericHeader
        def self.parse_value(v, _options = {})
          ParsedValue.new(v.to_i) if v
        end

        def default_name
          'Retry-After'
        end
      end

      class WWWAuthenticateHeader < GenericHeader
        def default_name
          'WWW-Authenticate'
        end
      end

      class AuthorizationHeader < GenericHeader
        def default_name
          'Authorization'
        end
      end

      class ProxyAuthenticateHeader < GenericHeader
        def default_name
          'Proxy-Authenticate'
        end
      end

      class ProxyAuthorizationHeader < GenericHeader
        def default_name
          'Proxy-Authorization'
        end
      end
      STANDARD_FORMAT = {
        'to' => ToHeader,
        'from' => FromHeader,
        'contact' => ContactHeader,
        'route' => RouteHeader,
        'record-route' => RecordRouteHeader,
        'cseq' => CSeqHeader,
        'refer-to' => ReferToHeader,
        'via' => ViaHeader,
        'call-id' => CallIDHeader,
        'p-asserted-identity' => PAssertedIdentityHeader,
        'p-charge-info' => PChargeInfoHeader,
        'p-preferred-identity' => PPreferredIdentityHeader,
        'max-forwards' => MaxForwardsHeader,
        'content-length' => ContentLengthHeader,
        'content-type' => ContentTypeHeader,
        'content-encoding' => ContentEncodingHeader,
        'allow' => AllowHeader,
        'accept' => AcceptHeader,
        'accept-encoding' => AcceptEncodingHeader,
        'accept-language' => AcceptLanguageHeader,
        'expires' => ExpiresHeader,
        'min-expires' => MinExpiresHeader,
        'date' => DateHeader,
        'require' => RequireHeader,
        'proxy-require' => ProxyRequireHeader,
        'unsupported' => UnsupportedHeader,
        'supported' => SupportedHeader,
        'subject' => SubjectHeader,
        'user-agent' => UserAgentHeader,
        'server' => ServerHeader,
        'warning' => WarningHeader,
        'reply-to' => ReplyToHeader,
        'retry-after' => RetryAfterHeader,
        'www-authenticate' => WWWAuthenticateHeader,
        'authorization' => AuthorizationHeader,
        'proxy-authenticate' => ProxyAuthenticateHeader,
        'proxy-authorization' => ProxyAuthorizationHeader
      }.with_indifferent_access

      COMPACT_FORMAT = {
        'i' => CallIDHeader,
        'm' => ContactHeader,
        'l' => ContentLengthHeader,
        'c' => ContentTypeHeader,
        'e' => ContentEncodingHeader,
        'f' => FromHeader,
        's' => SubjectHeader,
        'k' => SupportedHeader,
        't' => ToHeader,
        'v' => ViaHeader
      }.with_indifferent_access

      def parse_line(line, options = {})
        options = options.with_indifferent_access

        line_number = options[:line_number]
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

      def order_by_line_number(headers)
        headers.sort! { |x, y| x.line_number <=> y.line_number }
      end
    end
  end
end
