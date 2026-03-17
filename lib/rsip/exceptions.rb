module RSIP
  class SIPError < StandardError; end
  class SIPParserError < SIPError; end
  class RFCABNFError < SIPParserError; end
end
