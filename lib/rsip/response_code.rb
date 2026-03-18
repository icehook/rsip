module RSIP
  # Wraps a SIP response code integer and exposes RFC 3261 Section 7.2
  # category semantics, canonical reason phrases, and dialog/forking predicates.
  class ResponseCode
    attr_reader :code

    def initialize(code)
      @code = code.to_i
    end

    # Returns the RFC 3261 category symbol for this response code.
    # Possible values: :provisional, :success, :redirect,
    # :client_error, :server_error, :global_failure.
    # Returns nil for codes outside 100-699.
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
    def reason_phrase
      RSIP::RESPONSE_CODES[@code]
    end

    # Returns true for 1xx Provisional responses.
    def provisional?
      @code >= 100 && @code <= 199
    end

    # Returns true for 2xx Success responses.
    def success?
      @code >= 200 && @code <= 299
    end

    # Returns true for 3xx Redirect responses.
    def redirect?
      @code >= 300 && @code <= 399
    end

    # Returns true for 4xx Client Error responses.
    def client_error?
      @code >= 400 && @code <= 499
    end

    # Returns true for 5xx Server Error responses.
    def server_error?
      @code >= 500 && @code <= 599
    end

    # Returns true for 6xx Global Failure responses.
    def global_failure?
      @code >= 600 && @code <= 699
    end

    # Returns true when a proxy MAY continue forking a request after
    # receiving this response (RFC 3261 Section 16.7).
    # Forking continues for provisional (still processing), redirect
    # (try new targets), and server error (try another server) classes.
    # Forking stops on success (2xx), client error (4xx), and global
    # failure (6xx) since those represent definitive outcomes.
    def can_fork?
      provisional? || redirect? || server_error?
    end

    # Returns true when this response class can affect dialog state,
    # i.e. provisional responses create early dialogs and success
    # responses create confirmed dialogs (RFC 3261 Sections 12, 13.2).
    def affects_dialog?
      provisional? || success?
    end

    def to_i
      @code
    end

    def to_s
      @code.to_s
    end

    def ==(other)
      case other
      when ResponseCode then @code == other.to_i
      when Integer      then @code == other
      else false
      end
    end

    def eql?(other)
      other.is_a?(ResponseCode) && @code == other.to_i
    end

    def hash
      @code.hash
    end
  end
end
