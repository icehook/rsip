$:.push File.join(File.dirname(__FILE__), '../lib')
$:.push File.join(File.dirname(__FILE__), '../spec')

require 'rsip'
require 'benchmark'
require 'support/blueprints'

include RSIP

Benchmark.bm do |bm|
  bm.report("parsing 100000 invites") do
    100000.times do
      sip_request = RSIP::Message.parse INVITE
    end
  end

  sip_request = RSIP::Message.parse INVITE

  bm.report("build 1000000 responses") do
    1000000.times do
      sip_response = sip_request.build_sip_response(1000)
    end
  end

  bm.report("parse 1000000 sip_uris") do
    1000000.times do
      sip_uri = RSIP::Message::Parser.parse_uri('sip:999#50246380762@cp108.routengn.net;otg=3;npdi=yes;rn=2123334545')
    end
  end

  sip_uri = RSIP::Message::Parser.parse_uri('sip:999#50246380762@cp108.routengn.net;otg=3;npdi=yes;rn=2123334545')

  bm.report("regenerate 1000000 sip_uris") do
    1000000.times do
      new_sip_uri = sip_uri.regenerate(:user => {:user => '777999#50246380763', :params => {'xyz' => 'doodoo'}}, :merge_params => {'ref' => '789'})
    end
  end
end