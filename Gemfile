# frozen_string_literal: true

source('https://rubygems.org')

gemspec

group :development, :test do
  gem 'builder', require: false
  gem 'bundler'
  gem 'rake'
  gem 'rubocop', '1.93.0', require: false
  gem 'rubocop-exception_messages', '0.2.0', require: false
  gem 'rubocop-performance', '1.27.0', require: false
  gem 'rubocop-rspec', '3.11.0', require: false
end

group :development do
  gem 'benchmark-ips'
  gem 'benchmark-memory'
  gem 'irb'
end

group :test do
  # Runs the specs in place of rspec and simplecov. (An exact version, as the
  # release job runs it too.)
  gem 'fast_rspec', '1.2.0', require: false
  gem 'rack-contrib', require: false
  gem 'rack-test', '~> 2.1'
  # ActiveSupport::XmlMini, Grape's XML backend without multi_xml, parses with
  # REXML, a bundled gem rather than a default one.
  gem 'rexml', require: false
end

platforms :jruby do
  gem 'racc'
end
