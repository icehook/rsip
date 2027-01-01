# frozen_string_literal: true

module RSIP
  module Auth
    module Identity
      # Parses and builds SIP Identity header values (RFC 8224 Section 7).
      #
      # The Identity header carries a PASSporT compact-JWS token followed by
      # semicolon-delimited parameters: +info+, +alg+, +ppt+, and optional
      # extension parameters.
      #
      # RFC 8224 Section 7 defines the Identity header field syntax:
      #   Identity = token SEMI identity-params
      #   identity-params = identity-param *(SEMI identity-param)
      #   identity-param = info-param / alg-param / ppt-param / extension-param
      #
      # This implementation:
      # - Parses parameters robustly (quoted values, angle brackets)
      # - Rejects duplicate info/alg/ppt, CR/LF, missing token/info/alg
      # - Validates HTTPS info URLs and ES256 algorithm
      # - Preserves unknown extension parameters in the parsed hash
      # - Builds canonical header values from structured data
      module HeaderValue
        ALLOWED_ALGORITHMS = %w[ES256].freeze

        # Parses a raw Identity header value into a structured hash.
        #
        # @param value [String] raw Identity header field value
        # @return [Hash{String => Object}] with keys:
        #   "token" — the PASSporT JWS token string
        #   "params" — hash of parameters (info, alg, ppt, and any extensions)
        #   "valid" — boolean
        #   "errors" — array of error messages (empty when valid)
        def self.parse(value)
          result = { "params" => {}, "errors" => [], "valid" => false }

          return result.merge("errors" => ["Identity value is required"]) if
            value.nil? || value.to_s.strip.empty?

          raw = value.to_s

          # Reject CR/LF
          if raw.include?("\r") || raw.include?("\n")
            return result.merge(
              "errors" => ["Identity header must not contain CR or LF characters"]
            )
          end

          # Split token from parameters — only split on the first semicolon
          # separating token from params, being careful about angle-bracket content
          params_start = _find_params_start(raw)
          token = params_start ? raw[0, params_start].strip : raw.strip
          params_str = params_start ? raw[(params_start + 1)..] : ""

          if token.empty?
            return result.merge("errors" => ["Identity token is missing"])
          end

          # Validate token has three dot-separated parts (compact JWS)
          if token.count(".") != 2 || token.split(".").any?(&:empty?)
            return result.merge(
              "errors" => ["Identity token must be a compact JWS with three non-empty parts"]
            )
          end

          params, counts = _parse_params(params_str)
          errors = []

          # RFC 8224 Section 7 allows exactly one info, alg, and ppt parameter.
          # _parse_params collapses repeats (last value wins), so a duplicate is
          # reported from the key counts collected during the same pass.
          %w[info alg ppt].each do |name|
            next unless counts[name].to_i > 1

            errors << "Duplicate #{name} parameter"
            params.delete(name)
          end

          # Validate required info param
          info = params.delete("info")
          if info.nil? || info.strip.empty?
            errors << "Identity header requires an info parameter"
          else
            info = info.strip
            if info.start_with?("<") && info.end_with?(">")
              info = info[1..-2]
            end
            if info.start_with?("\"") && info.end_with?("\"")
              info = info[1..-2]
            end
            unless info.match(%r{\Ahttps://.+}i)
              errors << "Identity info parameter must be an HTTPS URL"
            end
            params["info"] = info
          end

          # Validate alg param
          alg = params.delete("alg")
          if alg.nil? || alg.strip.empty?
            errors << "Identity header requires an alg parameter"
          else
            alg = alg.strip
            alg = alg[1..-2] if alg.start_with?("<") && alg.end_with?(">")
            alg = alg[1..-2] if alg.start_with?("\"") && alg.end_with?("\"")
            unless ALLOWED_ALGORITHMS.include?(alg)
              errors << "Unsupported Identity alg: #{alg}"
            end
            params["alg"] = alg
          end

          # Process ppt parameter if present
          ppt = params.delete("ppt") if params.key?("ppt")
          if ppt
            ppt = ppt.strip
            ppt = ppt[1..-2] if ppt.start_with?("<") && ppt.end_with?(">")
            ppt = ppt[1..-2] if ppt.start_with?("\"") && ppt.end_with?("\"")
            params["ppt"] = ppt
          end

          # Check for duplicate params (already handled by delete pattern above)

          result.merge(
            "token" => token,
            "params" => params,
            "valid" => errors.empty?,
            "errors" => errors
          )
        end

        # Builds an Identity header value from components.
        #
        # @param token [String] PASSporT compact JWS token
        # @param info [String] certificate reference URL (HTTPS)
        # @param alg [String] JOSE algorithm (default: ES256)
        # @param ppt [String, nil] PASSporT profile (e.g., "shaken")
        # @param extra_params [Hash] additional extension parameters
        # @return [String] canonical Identity header value
        # @raise [ArgumentError] on invalid inputs
        def self.build(token:, info:, alg: "ES256", ppt: nil, extra_params: {})
          unless ALLOWED_ALGORITHMS.include?(alg)
            raise ArgumentError, "Unsupported algorithm: #{alg}"
          end

          unless info.to_s.match(%r{\Ahttps://.+}i)
            raise ArgumentError, "info must be an HTTPS URL"
          end

          if token.nil? || token.strip.empty?
            raise ArgumentError, "token is required"
          end

          parts = [token]
          parts << "info=<#{info}>"
          parts << "alg=#{alg}"
          parts << "ppt=#{ppt}" if ppt

          extra_params.each do |k, v|
            parts << "#{k}=#{v}"
          end

          parts.join(";")
        end

        private

        # Parses semicolon-delimited parameters from an Identity header value.
        #
        # Handles quoted and angle-bracketed values, including escaped quotes,
        # so separators inside either form stay part of the value. Extension
        # parameters are preserved as their raw string values.
        #
        # @param params_str [String] the parameter portion of the header value
        # @return [Array(Hash, Hash)] parameter key-value pairs (keys lowercase,
        #   values unquoted) and the number of segments seen per normalized key
        def self._parse_params(params_str)
          result = {}
          counts = Hash.new(0)
          return [result, counts] if params_str.nil? || params_str.strip.empty?

          # Track bracket depth to handle angle brackets in parameter values
          depth = 0
          quoted = false
          escaped = false
          current_chars = []

          params_str.each_char do |c|
            if escaped
              escaped = false
              current_chars << c
            elsif quoted && c == "\\"
              escaped = true
              current_chars << c
            elsif c == "\""
              quoted = !quoted
              current_chars << c
            elsif quoted || c != ";"
              depth += 1 if !quoted && c == "<"
              depth -= 1 if !quoted && c == ">"
              current_chars << c
            elsif depth.zero?
              _add_param(result, counts, current_chars.join.strip)
              current_chars = []
            else
              current_chars << c
            end
          end

          _add_param(result, counts, current_chars.join.strip) unless current_chars.empty?

          [result, counts]
        end
        private_class_method :_parse_params

        # Adds a single key=value parameter to the result hash and its key count.
        def self._add_param(result, counts, segment)
          return if segment.empty?

          key, value = segment.split("=", 2)
          k = key.strip.downcase
          return if k.empty?

          counts[k] += 1

          if value
            v = value.strip
            # Remove surrounding angle brackets or quotes
            v = v[1..-2] if v.start_with?("<") && v.end_with?(">")
            v = v[1..-2] if v.start_with?("\"") && v.end_with?("\"")
            result[k] = v
          else
            result[k] = nil
          end
        end
        private_class_method :_add_param

        # Finds the start of parameters (first semicolon outside quotes and brackets).
        #
        # RFC 8224 permits angle-bracketed URIs in the info parameter, and those
        # may contain semicolons (e.g., SIP URIs in extension params). Token
        # substrings may themselves contain parameter-like text, so only a
        # semicolon outside quotes and brackets starts the parameter list.
        #
        # @param raw [String] raw Identity value
        # @return [Integer, nil] index of the first parameter semicolon, or nil
        def self._find_params_start(raw)
          depth = 0
          quoted = false
          escaped = false
          raw.each_char.with_index do |c, i|
            if escaped
              escaped = false
            elsif quoted && c == "\\"
              escaped = true
            elsif c == "\""
              quoted = !quoted
            elsif quoted
              next
            elsif c == "<"
              depth += 1
            elsif c == ">"
              depth -= 1
            elsif c == ";" && depth.zero?
              return i
            end
          end
          nil
        end
        private_class_method :_find_params_start
      end
    end
  end
end
