source 'https://rubygems.org'

# Specify your gem's dependencies in rsip.gemspec
gemspec

group :development do
  gem 'ruby-lsp', require: false
  gem 'yard', '>= 0.9.20', require: false
end

platforms :jruby do
  gem 'json-jruby', '~> 1.5.0'
end

platforms :ruby do
  gem 'yajl-ruby', '>= 1.2.0'
end
