require "spec_helper"
require "fileutils"
require "tmpdir"

RSpec.describe "gem package" do
  let(:specification) { Gem::Specification.load(File.expand_path("../rsip.gemspec", __dir__)) }

  it "ships the library and public release documentation only" do
    expect(specification.files).to include("lib/rsip.rb", "README.md", "CHANGELOG.md")
    expect(specification.files).to all(match(%r{\A(?:lib/|README\.md\z|CHANGELOG\.md\z|LICENSE)}))
  end

  # A source archive has no .git directory, so the manifest must not depend on
  # one: gem build is run from an unpacked tarball on many platforms.
  it "finds library and release files in an unpacked source archive" do
    root = File.expand_path("..", __dir__)

    Dir.mktmpdir do |archive|
      %w[lib README.md CHANGELOG.md LICENSE rsip.gemspec].each do |entry|
        FileUtils.cp_r(File.join(root, entry), archive)
      end

      packaged = Gem::Specification.load(File.join(archive, "rsip.gemspec"))
      expect(packaged.files).to include("lib/rsip.rb", "lib/rsip/version.rb", "README.md", "CHANGELOG.md",
                                        "LICENSE")
    end
  end

  # The install gate and the Core tier metadata must state the same floor, and
  # CI exercises Core on Ruby 3.0, so that is the floor both advertise.
  it "advertises the same minimum Ruby version for installation and the Core tier" do
    minimum = Gem::Requirement.new(specification.metadata.fetch("rsip.core_ruby"))
    expect(specification.required_ruby_version).to eq(minimum)
    expect(minimum).to be_satisfied_by(Gem::Version.new("3.0"))
    expect(minimum).not_to be_satisfied_by(Gem::Version.new("2.7"))
  end
end
