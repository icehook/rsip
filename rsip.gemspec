# -*- encoding: utf-8 -*-
lib = File.expand_path('../lib', __FILE__)
$LOAD_PATH.unshift(lib) unless $LOAD_PATH.include?(lib)
require 'rsip/version'

Gem::Specification.new do |gem|
  gem.name          = "rsip"
  gem.version       = RSIP::VERSION
  gem.authors       = ["klarrimore"]
  gem.email         = ["klarrimore@icehook.com"]
  gem.description   = %q{A basic Ruby SIP parser and builder}
  gem.summary       = %q{A very simple SIP parser and builder that doesn't aim to be RFC compliant}
  gem.homepage      = "http://github.com/icehook/rsip"

  gem.files         = `git ls-files`.split($/)
  gem.executables   = gem.files.grep(%r{^bin/}).map{ |f| File.basename(f) }
  gem.test_files    = gem.files.grep(%r{^(test|spec|features)/})
  gem.require_paths = ["lib"]

  gem.add_development_dependency 'rspec', '~> 2.13.0'
  gem.add_development_dependency 'bundler', '>= 1.8.4'
  gem.add_development_dependency 'ffaker', '>= 1.13.0'
  gem.add_runtime_dependency 'multi_json', '>= 1.1'
  gem.add_runtime_dependency 'hashie', '>= 2.1.1'
  gem.add_runtime_dependency 'i18n', '~> 0.6.1'
  gem.add_runtime_dependency 'activesupport', '~> 4.0.0'
  gem.add_runtime_dependency 'pry', '>= 0.9.12.0'
end
