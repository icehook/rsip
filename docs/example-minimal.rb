require "rsip/agent/configuration"
require "rsip/agent/lifecycle"
require "rsip/agent/event_loop"
require "rsip/agent/messaging"

config = RSIP::Agent::Configuration.build do |c|
  c.sip do |sip|
    sip.aor = "sip:alice@example.com"
    sip.outbound_proxy = "sip:proxy.example.com"
    sip.credentials = { "username" => "alice", "password" => "secret" }
  end
end

agent = RSIP::Agent.new(config)
agent.send(:set_transport_sender, lambda { |_request| true })
agent.on(:message_sent) { |p| puts "sent #{p[:id]} to #{p[:to]}" }
agent.start
agent.send_message("sip:bob@example.com", "hello")
sleep 0.1
agent.stop
