module RSIP
  module Message
    # JSON-safety helpers for exporting and reconstructing message bodies.
    # Shared by {SIPRequest#to_h}, {SIPResponse#to_h}, and {Message.from_h}
    # via {FromH}, so neither message class reaches into the other.
    module BodyExport
      # Encodes the body into the export per the JSON-safety contract:
      # UTF-8-safe bodies keep the plain string; bodies that are not valid
      # UTF-8 are base64 encoded and marked with "body_encoding" => "base64"
      # so JSON.dump works and {Message.from_h} can restore byte-identical
      # wire format.
      #
      # @param export [Hash] the to_h export being built (mutated and returned)
      # @param body [String, nil] raw body bytes
      # @return [Hash] the export with "body" and optional "body_encoding" set
      def self.encode(export, body)
        if body && !body.empty? && !body.dup.force_encoding("UTF-8").valid_encoding?
          export["body_encoding"] = "base64"
          export["body"] = [body.to_s].pack("m0")
        else
          export["body"] = body
        end
        export
      end

      # Decodes an exported body back to its raw bytes when the base64 marker
      # is present. Returns the plain body string otherwise.
      #
      # @param export [Hash] a to_h export with String keys
      # @return [String, nil] raw body bytes
      def self.decode(export)
        body = export["body"]
        return body unless body && export["body_encoding"] == "base64"

        body.unpack1("m0").b
      end
    end
  end
end
