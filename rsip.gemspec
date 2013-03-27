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

  gem.add_development_dependency 'rspec', '>= 2.9.0'
  gem.add_development_dependency 'bundler'
  gem.add_development_dependency 'ffaker', '>= 1.13.0'
  gem.add_runtime_dependency 'multi_json',  '~> 1.3.7'
  gem.add_runtime_dependency 'oj', '~> 1.4.7'
  gem.add_runtime_dependency 'hashie', '~> 2.0.2'
  gem.add_runtime_dependency 'i18n'
  gem.add_runtime_dependency 'activesupport', '>= 3.0.0'
  gem.add_runtime_dependency 'yajl-ruby', '~> 1.1.0'
  gem.add_runtime_dependency 'iconv', '~> 1.0.2'
end

