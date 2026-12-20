require "spec_helper"

RSpec.describe "gem package" do
  let(:specification) { Gem::Specification.load(File.expand_path("../rsip.gemspec", __dir__)) }

  it "ships the library and public release documentation only" do
    expect(specification.files).to include("lib/rsip.rb", "README.md", "CHANGELOG.md")
    expect(specification.files).to all(match(%r{\A(?:lib/|README\.md\z|CHANGELOG\.md\z|LICENSE)}))
  end
end
