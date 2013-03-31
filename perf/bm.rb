$:.push File.join(File.dirname(__FILE__), '../lib')
$:.push File.join(File.dirname(__FILE__), '../spec')

require 'rsip'
require 'benchmark'
require 'support/blueprints'

include RSIP

Benchmark.bm do |bm|
  bm.report("parsing 1000 invites") do
    1000.times do
      sip_request = RSIP::Message.parse INVITE
    end
  end

  sip_request = RSIP::Message.parse INVITE

  bm.report("build 1000 responses") do
    10000.times do
      sip_response = sip_request.build_sip_response(1000)
    end
  end
end