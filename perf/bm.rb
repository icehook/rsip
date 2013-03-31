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
end