require "rsip/agent/configuration"
require "rsip/agent/lifecycle"
require "rsip/agent/event_loop"
require "rsip/agent/messaging"

config = RSIP::Agent.from_config("config/rsip-agent.yml") do |c|
  c.transport do |t|
    t.keep_alive = 40
  end
end

agent = RSIP::Agent.new(config)

agent.on(:transport_up) { puts "transport up" }
agent.on(:transport_down) { puts "transport down" }
agent.on(:message) { |req| puts "MESSAGE built call-id=#{req.call_id}" }
agent.on(:message_sent) { |p| puts "sent #{p[:id]} to #{p[:to]}" }
agent.on(:message_failed) { |p| puts "failed #{p[:id]} error=#{p[:error]}" }

# Replace with real transport integration in production.
agent.send(:set_transport_sender, lambda { |_request| true })

agent.start
agent.emit_async(:transport_up)
agent.send_message("sip:bob@example.com", "hello from full example", :content_type => "text/plain")
sleep 0.1
agent.emit_async(:transport_down)
sleep 0.1
agent.stop
