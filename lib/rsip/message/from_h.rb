module RSIP
  module Message
    # Reconstruction of a message from a {SIPRequest#to_h} / {SIPResponse#to_h}
    # export. Kept in its own file so the {Message} module body stays focused
    # on parsing.
    module FromH
      extend self

      # Reconstructs a message from a {SIPRequest#to_h} / {SIPResponse#to_h}
      # export (String keys, as produced by to_h and preserved by JSON
      # round-trip).
      #
      # Headers rebuild from the exported raw header lines ("headers" -> "_raw")
      # through {Header.parse_line}, so serialization is byte-identical: parsed
      # plain values alone are lossy (display names, header params, compact
      # forms). The heading (start line) rebuilds from the exported method,
      # request URI, and version, or status code, reason, and version for a
      # response; the body from the exported "body". The reconstructed message
      # serializes to the same wire format as the original.
      #
      # @param hash [Hash] to_h export with String keys
      # @return [SIPRequest, SIPResponse]
      # @raise [SIPError] if the export is missing required heading data
      # @see Message.from_h
      # @see SIPRequest#to_h
      # @see SIPResponse#to_h
      def from_h(hash)
        raise SIPError, "Missing message type in export" unless hash["type"]

        headers = hash.dig("headers", "_raw").to_a.map do |line|
          Header.parse_line(line)
        end.compact

        if hash["type"] == "request"
          _rebuild_request(hash, headers)
        else
          _rebuild_response(hash, headers)
        end
      end

      private

      # Rebuilds a SIPRequest from heading and body fields of the export.
      def _rebuild_request(hash, headers)
        start_line = "#{hash['method']} #{hash['request_uri']['full']} SIP/#{hash['version']}"
        heading = Parser.parse_request_line(start_line)
        raise SIPError, "Malformed request heading in export" unless heading

        heading = heading.with_indifferent_access
        heading[:uri] = SIPURI.new(hash["request_uri"])
        body = BodyExport.decode(hash)
        data = SIPRequest.serialize_sip(start_line, headers, body && !body.empty? ? body : nil)
        SIPRequest.new(data, heading, headers)
      end

      # Rebuilds a SIPResponse from heading and body fields of the export.
      def _rebuild_response(hash, headers)
        start_line = "SIP/#{hash['version']} #{hash['status_code']} #{hash['reason']}"
        heading = Parser.parse_response_line(start_line)
        raise SIPError, "Malformed response heading in export" unless heading

        body = BodyExport.decode(hash)
        data = SIPResponse.serialize_sip(start_line, headers, body && !body.empty? ? body : nil)
        SIPResponse.new(data, heading, headers)
      end
    end
  end
end
