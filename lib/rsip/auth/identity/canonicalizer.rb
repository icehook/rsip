# frozen_string_literal: true

module RSIP
  module Auth
    module Identity
      # Canonical JSON serialization for PASSporT tokens.
      #
      # RFC 8225 Section 9 specifies that PASSporT header and payload JSON
      # objects MUST be serialized with keys in lexicographic (byte-wise)
      # order before signing. This ensures that the signature covers a
      # deterministic representation independent of the JSON encoder.
      #
      # RFC 8588 Section 8 extends this to SHAKEN profile claims.
      class Canonicalizer
        # Canonicalizes a Hash to a deterministic JSON string.
        #
        # Keys are serialized in strict ASCIIbetical (byte-wise) order.
        # Nested hashes are recursively canonicalized.
        #
        # @param hash [Hash] the object to canonicalize
        # @return [String] canonical JSON string
        # @raise [ArgumentError] when input is not a Hash
        def self.call(hash)
          raise ArgumentError, "Canonicalizer requires a Hash" unless hash.is_a?(Hash)

          _canonicalize_object(hash)
        end

        # Alias for {.call}
        def self.canonicalize(hash)
          call(hash)
        end

        # @api private
        def self._canonicalize_object(obj)
          keys = obj.keys.map(&:to_s).sort
          pairs = keys.map do |k|
            v = obj[k]
            "#{_json_escape(k.to_s)}:#{_canonicalize_value(v)}"
          end
          "{#{pairs.join(',')}}"
        end

        # @api private
        def self._canonicalize_value(val)
          case val
          when String   then _json_escape(val)
          when Integer  then val.to_s
          when TrueClass, FalseClass then val.to_s
          when NilClass then "null"
          when Array    then "[#{val.map { |e| _canonicalize_value(e) }.join(',')}]"
          when Hash     then _canonicalize_object(val)
          else
            raise ArgumentError,
                  "Unsupported PASSporT JSON value type: #{val.class}"
          end
        end

        # @api private
        def self._json_escape(str)
          escaped = str.to_s.gsub("\\", "\\\\\\\\")
                       .gsub("\"", "\\\"")
                       .gsub("\b", "\\b")
                       .gsub("\f", "\\f")
                       .gsub("\n", "\\n")
                       .gsub("\r", "\\r")
                       .gsub("\t", "\\t")
          escaped = escaped.gsub(/[^\x20-\x7e]/) { |character| format("\\u%04x", character.ord) }
          "\"#{escaped}\""
        end

        private_class_method :_canonicalize_object, :_canonicalize_value,
                             :_json_escape
      end
    end
  end
end
