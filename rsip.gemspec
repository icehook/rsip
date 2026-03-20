lib = File.expand_path('lib', __dir__)
$LOAD_PATH.unshift(lib) unless $LOAD_PATH.include?(lib)
require 'rsip/version'

Gem::Specification.new do |gem|
  gem.name          = 'rsip'
  gem.version       = RSIP::VERSION
  gem.authors       = ['klarrimore']
  gem.email         = ['klarrimore@icehook.com']
  gem.description   = 'A basic Ruby SIP parser and builder'
  gem.summary       = "A very simple SIP parser and builder that doesn't aim to be RFC compliant"
  gem.homepage      = 'http://github.com/icehook/rsip'

  gem.files         = `git ls-files`.split($/)
  gem.executables   = gem.files.grep(%r{^bin/}).map { |f| File.basename(f) }
  gem.test_files    = gem.files.grep(%r{^(test|spec|features)/})
  gem.require_paths = ['lib']
  gem.required_ruby_version = '>= 2.4'

  # Core development dependencies
  gem.add_development_dependency 'bundler', '>= 1.8.4'
  gem.add_development_dependency 'factory_bot', '>= 5.0.2'
  gem.add_development_dependency 'faker', '>= 2.19.0'
  gem.add_development_dependency 'ffaker', '>= 1.13.0'
  gem.add_development_dependency 'pry', '>= 0.9.12.0'
  gem.add_development_dependency 'rspec', '~> 3.0'
  gem.add_development_dependency 'rubocop', '>= 0.80.0'
  gem.add_development_dependency 'ruby-lsp', '>= 0.1.29'
  gem.add_development_dependency 'ruby-lsp-rspec', '>= 0.1.29'
  gem.add_development_dependency 'yard', '>= 0.9.20'

  # Agent tier development dependencies (Ruby >= 3.3 only).
  # async requires Ruby >= 3.1; the agent tier requires Ruby >= 3.3.
  if Gem::Version.new(RUBY_VERSION) >= Gem::Version.new('3.3')
    gem.add_development_dependency 'async', '~> 2.0'
    gem.add_development_dependency 'async-io', '~> 1.0'
    gem.add_development_dependency 'async-websocket', '~> 0.26'
    gem.add_development_dependency 'io-event', '~> 1.0'
  end

  # Runtime dependencies
  gem.add_runtime_dependency 'activesupport', '>= 4.0'
  gem.add_runtime_dependency 'hashie', '>= 2.1.1'
  gem.add_runtime_dependency 'i18n', '>= 0.6.1'
  gem.add_runtime_dependency 'multi_json', '>= 1.1'
  gem.add_runtime_dependency 'yaml', '>= 0.4.0'

  # Tier compatibility metadata:
  # - Core tier (require "rsip"): Ruby >= 2.4
  # - Agent tier (require "rsip/agent"): Ruby >= 3.3
  gem.metadata['rsip.core_ruby'] = '>= 2.4'
  gem.metadata['rsip.agent_ruby'] = '>= 3.3'
end
