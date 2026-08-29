require "spec_helper"

describe RSIP do
  it "can convert ip to fqdn" do
    RSIP.ip_to_fqdn("127.0.0.1").should =~ /localhost/
  end

  it "can convert fqdn to ip" do
    ["::1", "127.0.0.1", "fe80::1%lo0"].include?(RSIP.fqdn_to_ip("localhost")).should be true
  end
end
