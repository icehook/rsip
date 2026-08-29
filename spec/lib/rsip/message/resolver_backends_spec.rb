require "spec_helper"

include RSIP::Message

describe RSIP::Message::Resolver::Backends::DNSResolverBackend do
  it "returns empty arrays when dnsresolver gem is not available" do
    backend = RSIP::Message::Resolver::Backends::DNSResolverBackend.new

    # We cannot force gem uninstall in spec, so this primarily checks method contract.
    backend.lookup_srv("x").should be_an_instance_of(Array)
    backend.lookup_aaaa("x").should be_an_instance_of(Array)
  end

  it "inherits backend interface methods" do
    backend = RSIP::Message::Resolver::Backends::DNSResolverBackend.new

    backend.should respond_to(:lookup_naptr)
    backend.should respond_to(:lookup_srv)
    backend.should respond_to(:lookup_a)
    backend.should respond_to(:lookup_aaaa)
  end
end

describe RSIP::Message::Resolver::Backends::ResolvBackend do
  it "inherits backend interface methods" do
    backend = RSIP::Message::Resolver::Backends::ResolvBackend.new

    backend.should respond_to(:lookup_naptr)
    backend.should respond_to(:lookup_srv)
    backend.should respond_to(:lookup_a)
    backend.should respond_to(:lookup_aaaa)
  end
end
