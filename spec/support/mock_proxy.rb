module SpecSupport
  class MockProxy
    Response = Struct.new(:status_code, :headers) do
      def headers_by_key(key)
        value = headers[key.to_s.downcase]
        return [] if value.nil?

        [Struct.new(:value).new(value)]
      end
    end

    attr_reader :requests

    def initialize(options = {})
      options = (options || {}).with_indifferent_access
      @mode = options[:mode] || :ok
      @expires = options[:expires] || 120
      @challenge_status = options[:challenge_status] || 401
      @requests = []
      @challenged = false
    end

    def handle(action)
      @requests << action

      case @mode
      when :ok
        ok_response(@expires)
      when :auth_once
        if action[:authorization].to_s.empty? && !@challenged
          @challenged = true
          challenge_response
        else
          ok_response(@expires)
        end
      when :auth_fail
        challenge_response
      else
        ok_response(@expires)
      end
    end

    def handle_unregister(_action)
      ok_response(0)
    end

    private

    def ok_response(expires)
      Response.new(200, { "expires" => expires.to_s })
    end

    def challenge_response
      Response.new(@challenge_status, {
        "www-authenticate" => "Digest realm=\"registrar.example.com\", nonce=\"nonce123\", algorithm=MD5, qop=\"auth\""
      })
    end
  end
end
