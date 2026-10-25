# The agent tier itself raises LoadError below Ruby 3.3 (see lib/rsip/agent.rb),
# so these specs only run where the tier is available.
if RUBY_VERSION < "3.3"
  RSpec.describe "RSIP agent tier" do
    it "requires Ruby >= 3.3" do
      skip "RSIP agent tier requires Ruby >= 3.3"
    end
  end
  return
end

require "spec_helper"

# The rest of spec/agent/ requires lib/rsip/agent/*.rb directly, which bypasses
# lib/rsip/agent.rb entirely. That let the documented entry point sit broken while
# the suite stayed green. These examples load it the way a user does, in a fresh
# subprocess so the already-loaded constants in this process cannot mask a failure.
RSpec.describe "require \"rsip/agent\"" do
  def fresh_require(body)
    `#{RbConfig.ruby} -Ilib -e "require 'rsip'; require 'rsip/agent'; #{body}" 2>/dev/null`.strip
  end

  it "loads the agent tier without raising" do
    fresh_require("puts 'loaded'").should == "loaded"
  end

  it "defines the transport classes it advertises" do
    result = fresh_require(
      "puts [RSIP::Transport::Manager, RSIP::Transport::UDP, " \
      "RSIP::Transport::TCP, RSIP::Transport::WebSocket].join(',')"
    )
    result.should == "RSIP::Transport::Manager,RSIP::Transport::UDP," \
                     "RSIP::Transport::TCP,RSIP::Transport::WebSocket"
  end

  it "defines the agent lifecycle, event, and messaging API" do
    result = fresh_require("puts RSIP::Agent::SUPPORTED_EVENTS.length")
    result.should == "8"
  end

  # async-io was folded into async 2.x. async-io 1.43 still requires async/wrapper,
  # which async 2.x removed, so requiring it here raised LoadError for the whole tier.
  # Nothing under lib/ references Async::IO; only Transport::WebSocket needs async.
  it "does not require async-io" do
    File.read("lib/rsip/agent.rb").should_not match(%r{async/io})
  end

  it "names no unused gem in the missing-dependency error" do
    message = File.read("lib/rsip/agent.rb")[/dependencies are missing[^"]*/]

    message.should_not be_nil
    message.should_not match(/async-io/)
  end

  it "declares no async-io dependency in the gemspec" do
    File.read("rsip.gemspec").should_not match(/add_\w*dependency "async-io"/)
  end
end
