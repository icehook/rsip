module RSIP
  module Message
    module Header
      extend self

      LINE_MATCH_REGEXP = /^([\S]*?)\s*:\s*([\s\S]*)$/

      class ToHeader < GenericHeader
        def self.parse_value(v, options = {})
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
        def self.parse_value(v, options = {})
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
        def self.parse_value(v, options = {})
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
        def self.parse_value(v, options = {})
          ParsedValue.new(v.split(/\s*,\s*/).collect { |d| Parser.parse_address_of_record(d) }) if v
        end
        def default_name
          'Route'
        end
      end

      class RecordRouteHeader < GenericHeader
        def self.parse_value(v, options = {})
          ParsedValue.new(v.split(/\s*,\s*/).collect { |d| Parser.parse_address_of_record(d) }) if v
        end
        def default_name
          'Record-Route'
        end
      end

      class CSeqHeader < GenericHeader
        def self.parse_value(v, options = {})
          m = v.match /(\d+)\s*([\S]+)/ if v

          if m
            ParsedValue.new({ 'seq' => (m[1].to_i if m[1]), 'method' => m[2] })
          end
        end
        def default_name
          'CSeq'
        end
      end

      class ReferToHeader < GenericHeader
        def self.parse_value(v, options = {})
          ParsedValue.new Parser.parse_address_of_record(v)
        end
        def default_name
          'Refer-To'
        end
      end

      class ViaHeader < GenericHeader
        def self.parse_value(v, options = {})
          m = v.match /SIP\s*\/\s*(\d+\.\d+)\s*\/\s*([\S]+)\s+([^\s;:]+)(?:\s*:\s*(\d+))?/ if v

          if m
            ParsedValue.new({'version' => m[1], 'protocol' => m[2], 'host' => m[3], 'port' => (m[4].to_i unless m[4].nil? || m[4].empty?)})
          end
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
      end

      class PAssertedIdentityHeader < GenericHeader
        def self.parse_value(v, options = {})
          ParsedValue.new Parser.parse_address_of_record(v)
        end
        def default_name
          'P-Asserted-Identity'
        end
      end

      class PChargeInfoHeader < GenericHeader
        def self.parse_value(v, options = {})
          ParsedValue.new Parser.parse_address_of_record(v)
        end
        def default_name
          'P-Charge-Info'
        end
      end

      class PPreferredIdentityHeader < GenericHeader
        def self.parse_value(v, options = {})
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
        def default_name
          'Supported'
        end
        def compact_name
          'k'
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
        'content-type' => ContentTypeHeader
      }.with_indifferent_access

      COMPACT_FORMAT = {
        'i' => CallIDHeader,
        'm' => ContactHeader,
        'l' => ContentLengthHeader,
        'c' => ContentTypeHeader,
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

        key, value = m[1], m[2]
        klass = STANDARD_FORMAT[key.downcase] || COMPACT_FORMAT[key.downcase]

        if klass
          klass.send :new, key, value, nil, :line_number => line_number
        else
          GenericHeader.new key, value, nil, :line_number => line_number
        end
      end

      def order_by_line_number(headers)
        headers.sort! { |x,y| x.line_number <=> y.line_number }
      end

    end
  end
end
