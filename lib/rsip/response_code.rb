module RSIP
  # Wraps a SIP response status code integer and exposes RFC 3261 Section 7.2
  # category semantics, canonical reason phrases, and dialog/forking predicates.
  #
  # RFC 3261 Section 7.2: SIP status codes are three-digit integers in the
  # range 100-699. The first digit defines the response class.
  # RFC 3261 Section 21: defines the complete set of SIP response codes.
  #
  # @example
  #   rc = RSIP::ResponseCode.new(200)
  #   rc.category      # => :success
  #   rc.reason_phrase # => "OK"
  #   rc.success?      # => true
  #   rc.can_fork?     # => false
  class ResponseCode
    # @return [Integer] the numeric status code
    attr_reader :code

    # @param code [Integer, String] SIP response status code
    def initialize(code)
      @code = code.to_i
    end

    # Returns the RFC 3261 category symbol for this response code.
    # Possible values: :provisional, :success, :redirect,
    # :client_error, :server_error, :global_failure.
    # Returns nil for codes outside 100-699.
    #
    # RFC 3261 Section 7.2: response class is determined by the first digit.
    # RFC 3261 Section 21.1-21.6: defines each response class.
    #
    # @return [Symbol, nil] category symbol or nil for out-of-range codes
    def category
      case @code
      when 100..199 then :provisional
      when 200..299 then :success
      when 300..399 then :redirect
      when 400..499 then :client_error
      when 500..599 then :server_error
      when 600..699 then :global_failure
      end
    end

    # Returns the canonical RFC 3261 reason phrase for this code,
    # or nil if the code is not a defined RFC code.
    #
    # RFC 3261 Section 21: defines reason phrases for all standard response codes.
    #
    # @return [String, nil]
    def reason_phrase
      RSIP::RESPONSE_CODES[@code]
    end

    # Returns true for 1xx Provisional responses.
    # RFC 3261 Section 21.1: 1xx responses indicate the request was received
    # and is being processed.
    # @return [Boolean]
    def provisional?
      @code >= 100 && @code <= 199
    end

    # Returns true for 2xx Success responses.
    # RFC 3261 Section 21.2: 2xx responses indicate the action was successfully
    # received, understood, and accepted.
    # @return [Boolean]
    def success?
      @code >= 200 && @code <= 299
    end

    # Returns true for 3xx Redirect responses.
    # RFC 3261 Section 21.3: 3xx responses provide information about new
    # location(s) for the called party.
    # @return [Boolean]
    def redirect?
      @code >= 300 && @code <= 399
    end

    # Returns true for 4xx Client Error responses.
    # RFC 3261 Section 21.4: 4xx responses indicate the request contains bad
    # syntax or cannot be fulfilled at this server.
    # @return [Boolean]
    def client_error?
      @code >= 400 && @code <= 499
    end

    # Returns true for 5xx Server Error responses.
    # RFC 3261 Section 21.5: 5xx responses indicate the server failed to
    # fulfill an apparently valid request.
    # @return [Boolean]
    def server_error?
      @code >= 500 && @code <= 599
    end

    # Returns true for 6xx Global Failure responses.
    # RFC 3261 Section 21.6: 6xx responses indicate the server has definitive
    # information that a particular user does not or cannot exist anywhere.
    # @return [Boolean]
    def global_failure?
      @code >= 600 && @code <= 699
    end

    # Returns true when a proxy MAY continue forking a request after
    # receiving this response (RFC 3261 Section 16.7).
    # Forking continues for provisional (still processing), redirect
    # (try new targets), and server error (try another server) classes.
    # Forking stops on success (2xx), client error (4xx), and global
    # failure (6xx) since those represent definitive outcomes.
    #
    # RFC 3261 Section 16.7: proxy behavior when receiving responses.
    #
    # @return [Boolean]
    def can_fork?
      provisional? || redirect? || server_error?
    end

    # Returns true when this response class can affect dialog state,
    # i.e. provisional responses create early dialogs and success
    # responses create confirmed dialogs (RFC 3261 Sections 12, 13.2).
    #
    # RFC 3261 Section 12.1.2: early dialog created on 1xx response.
    # RFC 3261 Section 13.2.2: confirmed dialog created on 2xx response.
    #
    # @return [Boolean]
    def affects_dialog?
      provisional? || success?
    end

    # @return [Integer] the numeric status code
    def to_i
      @code
    end

    # @return [String] the status code as a string
    def to_s
      @code.to_s
    end

    # Compares this code to another {ResponseCode} or Integer for equality.
    # @param other [ResponseCode, Integer, Object]
    # @return [Boolean]
    def ==(other)
      case other
      when ResponseCode then @code == other.to_i
      when Integer      then @code == other
      else false
      end
    end

    # @param other [Object]
    # @return [Boolean]
    def eql?(other)
      other.is_a?(ResponseCode) && @code == other.to_i
    end

    # @return [Integer] hash value based on the status code
    def hash
      @code.hash
    end
  end
end
