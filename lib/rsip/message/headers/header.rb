module RSIP
  module Message
    module Header
      extend self

      class ToHeader < GenericHeader
        class << self
          def default_name
            'To'
          end
          def compact_name
            't'
          end
          def parse_value(v, options = {})
            ParsedValue.new Parser.parse_address_of_record(v)
          end
        end
      end

      class FromHeader < GenericHeader
        class << self
          def default_name
            'From'
          end
          def compact_name
            'f'
          end
          def parse_value(v, options = {})
            ParsedValue.new Parser.parse_address_of_record(v)
          end
        end
      end

      class ContactHeader < GenericHeader
        class << self
          def default_name
            'Contact'
          end
          def compact_name
            'm'
          end
          def parse_value(v, options = {})
            ParsedValue.new(v.split(/\s*,\s*/).collect { |d| Parser.parse_address_of_record(d) }) if v
          end
        end
      end

      class RouteHeader < GenericHeader
        class << self
          def default_name
            'Route'
          end
          def parse_value(v, options = {})
            ParsedValue.new(v.split(/\s*,\s*/).collect { |d| Parser.parse_address_of_record(d) }) if v
          end
        end
      end

      class RecordRouteHeader < GenericHeader
        class << self
          def default_name
            'Record-Route'
          end
          def parse_value(v, options = {})
            ParsedValue.new(v.split(/\s*,\s*/).collect { |d| Parser.parse_address_of_record(d) }) if v
          end
        end
      end

      class CSeqHeader < GenericHeader
        class << self
          def default_name
            'CSeq'
          end
          def parse_value(v, options = {})
            m = v.match /(\d+)\s*([\S]+)/ if v

            if m
              ParsedValue.new({ 'seq' => (m[1].to_i if m[1]), 'method' => m[2] })
            end
          end
        end
      end

      class ReferToHeader < GenericHeader
        class << self
          def default_name
            'Refer-To'
          end
          def parse_value(v, options = {})
            ParsedValue.new Parser.parse_address_of_record(v)
          end
        end
      end

      class ViaHeader < GenericHeader
        class << self
          def default_name
            'Via'
          end
          def compact_name
            'v'
          end
          def parse_value(v, options = {})
            m = v.match /SIP\s*\/\s*(\d+\.\d+)\s*\/\s*([\S]+)\s+([^\s;:]+)(?:\s*:\s*(\d+))?/ if v

            if m
              ParsedValue.new({'version' => m[1], 'protocol' => m[2], 'host' => m[3], 'port' => (m[4].to_i unless m[4].nil? || m[4].empty?)})
            end
          end
        end
      end

      class CallIDHeader < GenericHeader
        class << self
          def default_name
            'Call-ID'
          end
        end
      end

      class PAssertedIdentityHeader < GenericHeader
        class << self
          def default_name
            'P-Asserted-Identity'
          end
        end
        def parse_value(v, options = {})
          ParsedValue.new Parser.parse_address_of_record(v)
        end
      end

      class PChargeInfoHeader < GenericHeader
        class << self
          def default_name
            'P-Charge-Info'
          end
          def parse_value(v, options = {})
            ParsedValue.new Parser.parse_address_of_record(v)
          end
        end
      end

      class PPreferredIdentityHeader < GenericHeader
        class << self
          def default_name
            'P-Preferred-Identity'
          end
          def parse_value(v, options = {})
            ParsedValue.new Parser.parse_address_of_record(v)
          end
        end
      end

      class MaxForwardsHeader < GenericHeader
        class << self
          def default_name
            'Max-Forwards'
          end
        end
      end

      class ContentTypeHeader < GenericHeader
        class << self
          def default_name
            'Content-Type'
          end
          def compact_name
            'c'
          end
        end
      end

      class ContentLengthHeader < GenericHeader
        class << self
          def default_name
            'Content-Length'
          end
          def compact_name
            'l'
          end
        end
      end

      class SupportedHeader < GenericHeader
        class << self
          def default_name
            'Supported'
          end
          def compact_name
            'k'
          end
        end
      end

      class SubjectHeader < GenericHeader
        class << self
          def default_name
            'Subject'
          end
          def compact_name
            's'
          end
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
      }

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
      }

      def parse_line(line, options = {})
        line_number = options['line_number']
        m = line.match /^([\S]*?)\s*:\s*([\s\S]*)$/ if line

        if m
          GenericHeader.new m[1], m[2], nil, 'line_number' => line_number
        end
      end

    end
  end
end