$:.push File.dirname(__FILE__)
require "pp"
require "uri"
require "cgi"
require "rsip/version"
require "active_support/core_ext/hash/indifferent_access"
require "active_support/core_ext/object/blank"
require "hashie"
require "resolv"
require "rsip/tree"
require "rsip/exceptions"
require "rsip/message/headers/parsed_value"
require "rsip/message/headers/generic_header"
require "rsip/message/headers/header"
require "rsip/message/sip_uri"
require "rsip/message/tel_uri"
require "rsip/message/parser"
require "rsip/grammar"
require "rsip/message/resolver/backend"
require "rsip/message/resolver/backends/resolv_backend"
require "rsip/message/resolver/backends/dnsresolver_backend"
require "rsip/message/resolver"
require "rsip/resolver"
require "rsip/message"
require "rsip/message/framing"
require "rsip/message/body"
require "rsip/message/sip_request"
require "rsip/message/sip_response"
require "rsip/message/cancel_helper"
require "rsip/message/bye_helper"
require "rsip/message/message_helper"
require "rsip/message/info_helper"
require "rsip/message/info_handler"
require "rsip/message/prack_helper"
require "rsip/message/refer_helper"
require "rsip/message/session_timer_helper"
require "rsip/message/reason_helper"
require "rsip/message/privacy_helper"
require "rsip/message/privacy_service"
require "rsip/message/replaces_helper"
require "rsip/message/refer_sub_helper"
require "rsip/message/subscribe_notify_helper"
require "rsip/message/options_handler"
require "rsip/message/update_helper"
require "rsip/message/early_media_helper"
require "rsip/message/history_info_helper"
require "rsip/message/diversion_helper"
require "rsip/message/security_agreement_helper"
require "rsip/message/charge_info_helper"
require "rsip/message/trusted_identity_helper"
require "rsip/message/resource_priority_helper"
require "rsip/message/caller_preferences"
require "rsip/message/content_language_helper"
require "rsip/dialog"
require "rsip/publication"
require "rsip/sdp"
require "rsip/rtp/telephone_event"
require "rsip/response_code"
require "rsip/transaction"
require "rsip/auth"
require "rsip/proxy"
require "rsip/registrar"
require "rsip/refer_subscription"
require "rsip/subscription"
require "rsip/registration_set"
require "rsip/registration"
require "rsip/outbound"
require "rsip/rtp"

# Top-level namespace for the RSIP SIP parsing and building library.
#
# Provides utility methods for DNS resolution helpers, a registry of RFC 3261
# response codes, and serves as the root namespace for all RSIP modules and classes.
#
# @example Parse a SIP request
#   message = RSIP::Message.parse(raw_sip_string)
#   message.method  # => "INVITE"
#
# @example Look up a response code reason phrase
#   RSIP::RESPONSE_CODES[200]  # => "OK"
module RSIP
  extend self

  # RFC 3261 Section 21: Canonical mapping of SIP response status codes to reason phrases.
  # @return [Hash{Integer => String}]
  RESPONSE_CODES = {
    100 => "Trying",
    180 => "Ringing",
    181 => "Call Being Forwarded",
    182 => "Call Queued",
    183 => "Session Progress",
    200 => "OK",
    202 => "Accepted",
    300 => "Multiple Choices",
    301 => "Moved Permanently",
    302 => "Moved Temporarily",
    305 => "Use Proxy",
    380 => "Alternative Service",
    400 => "Bad Request",
    401 => "Unauthorized",
    402 => "Payment Required",
    403 => "Forbidden",
    404 => "Not Found",
    405 => "Method Not Allowed",
    406 => "Not Acceptable",
    407 => "Proxy Authentication Required",
    408 => "Request Timeout",
    409 => "Conflict",
    410 => "Gone",
    411 => "Length Required",
    413 => "Request Entity Too Large",
    414 => "Request URI Too Long",
    415 => "Unsupported Media Type",
    416 => "Unsupported URI Scheme",
    420 => "Bad Extension",
    421 => "Extension Required",
    423 => "Interval Too Brief",
    428 => "Use Identity Header",
    436 => "Bad Identity-Info",
    437 => "Unsupported Certificate",
    438 => "Invalid Identity Header",
    480 => "Temporarily Unavailable",
    481 => "Call/Transaction Does Not Exist",
    482 => "Loop Detected",
    483 => "Too Many Hops",
    484 => "Address Incomplete",
    485 => "Ambiguous",
    486 => "Busy Here",
    487 => "Request Terminated",
    488 => "Not Acceptable Here",
    491 => "Request Pending",
    493 => "Undecipherable",
    500 => "Server Internal Error",
    501 => "Not Implemented",
    502 => "Bad Gateway",
    503 => "Service Unavailable",
    504 => "Server Time-Out",
    505 => "Version Not Supported",
    513 => "Message Too Large",
    600 => "Busy Everywhere",
    603 => "Declined",
    604 => "Does Not Exist Anywhere",
    605 => "Not Acceptable"
  }

  # Returns the canonical RFC 3261 response code mapping.
  #
  # @return [Hash{Integer => String}] mapping of status code integers to reason phrase strings
  def response_codes
    RESPONSE_CODES
  end

  # Resolves a fully-qualified domain name to a single IP address string.
  # Returns the input unchanged when it is already a numeric IP address.
  #
  # @param fqdn [String] hostname or IP address string
  # @return [String] resolved IP address, or the original string if already numeric
  def fqdn_to_ip(fqdn)
    if Resolv::AddressRegex =~ fqdn
      fqdn
    else
      Resolv.getaddress(fqdn)
    end
  end

  # Resolves a fully-qualified domain name to all associated IP address strings.
  # Returns the input unchanged when it is already a numeric IP address.
  #
  # @param fqdn [String] hostname or IP address string
  # @return [Array<String>, String] array of resolved IP addresses, or the original string if already numeric
  def fqdn_to_ips(fqdn)
    if Resolv::AddressRegex =~ fqdn
      fqdn
    else
      Resolv.getaddresses(fqdn)
    end
  end

  # Performs a reverse DNS lookup for an IP address, returning the FQDN.
  # Returns the input unchanged when it is not a numeric IP address.
  #
  # @param ip [String] IP address string
  # @return [String] resolved hostname, or the original string if not a numeric IP
  def ip_to_fqdn(ip)
    if Resolv::AddressRegex =~ ip
      Resolv.getname(ip)
    else
      ip
    end
  end
end
