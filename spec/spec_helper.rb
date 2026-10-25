$:.push File.expand_path("../lib", __dir__)
require "bundler/setup"
require "rsip"
require "rsip/message/subscribe_notify_helper"

Dir[File.join(File.dirname(__FILE__), "support/**/*.rb")].each { |f| require f }

# Top-level aliases so specs can reference core types without the RSIP::
# prefix.  A bare top-level `include RSIP` is not used here: it would extend
# Object and leak RSIP::VERSION into every module's ancestor chain (breaking
# IO::Buffer::VERSION under Ruby 4 when async is loaded in the same process).
%w[
  Message
  Dialog
  Registration
  RegistrationSet
  Proxy
  Transaction
  Grammar
  Auth
  SIPError
  SIPParserError
  RFCABNFError
].each do |name|
  Object.const_set(name, RSIP.const_get(name)) unless Object.const_defined?(name, false)
end
{
  "SIPRequest" => RSIP::Message::SIPRequest,
  "SIPResponse" => RSIP::Message::SIPResponse,
  "SIPURI" => RSIP::Message::SIPURI,
  "TelURI" => RSIP::Message::TelURI,
  "SIPUser" => RSIP::Message::SIPURI::SIPUser,
  "Header" => RSIP::Message::Header,
}.each do |name, klass|
  Object.const_set(name, klass) unless Object.const_defined?(name, false)
end

# See http://rubydoc.info/gems/rspec-core/RSpec/Core/Configuration
RSpec.configure do |config|
  config.run_all_when_everything_filtered = true
  config.filter_run :focus

  config.expect_with :rspec do |c|
    c.syntax = %i[should expect]
  end

  # Run specs in random order to surface order dependencies. If you find an
  # order dependency, you can debug it by fixing the order dependency, or
  # you can disable the randomization for the remainder of the run.
  #     --seed 1234
  config.order = "random"
end
