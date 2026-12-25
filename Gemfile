# frozen_string_literal: true

source 'https://rubygems.org'

gemspec

gem 'rake', '~> 13.0'
gem 'rspec', '~> 3.13'
gem 'rubocop', '~> 1.80', require: false
gem 'rubocop-performance', '~> 1.25', require: false
gem 'rubocop-rspec', '~> 3.6', require: false
gem 'webmock', '~> 6.0'

# the page of keys in an application is tried in a real one
gem 'railties', '>= 7.1', require: false

# optional for who uses the gem: finding works without it
group :pictures do
  gem 'ruby-vips', '~> 2.2', require: false
end
