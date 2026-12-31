# frozen_string_literal: true

require 'simplecov'
SimpleCov.start unless ENV['COVERAGE'] == 'false'

require_relative 'support/ignore_gem_warnings'

require 'rubygems'
require 'bundler'
Bundler.require :default, :test

Grape.deprecator.behavior = :raise

%w[support].each do |dir|
  Dir["#{File.dirname(__FILE__)}/#{dir}/**/*.rb"].each do |file|
    require file
  end
end

Grape.config.lint = true # lint all apis by default
# Enabled in CI so that future test additions which accidentally mask
# Grape::Endpoint instance methods via helpers surface as warnings.
# Specs that need to toggle it explicitly should restore it to +true+ in their +after+.
Grape.config.warn_on_helper_overrides = true
# Off for the suite: a spec that subscribes to Grape's notifications is tagged
# +:instrumentation+, which turns them on for its examples.
Grape.config.instrumentation = false
# Grape 5.0's default content types, without XML: an example that serves XML
# declares it. One that needs XML among the defaults sets this back to true,
# silencing the deprecation it warns with.
Grape.config.allow_undeclared_xml = false
Grape::Util::Registry.include(Deregister)
Rack::MockResponse.include(ParseJsonBody)

# The default value for this setting is true in a standard Rails app,
# so it should be set to true here as well to reflect that.
I18n.enforce_available_locales = true

RSpec.configure do |config|
  config.include Rack::Test::Methods
  config.include Spec::Support::Helpers
  config.raise_errors_for_deprecations!
  config.filter_run_when_matching :focus

  config.before(:all) { Grape::Util::InheritableSetting.reset_global! }
  config.before { Grape::Util::InheritableSetting.reset_global! }

  # An example that prints fails, so that a new warning is noticed. Expect what
  # it prints on purpose, with +output(...).to_stderr+ or +to_stdout+.
  config.around do |example|
    streams = [$stdout, $stderr]
    $stdout = $stderr = printed = StringIO.new
    example.run
    expect(printed.string).to be_empty, "expected the example to print nothing, but it printed:\n#{printed.string}"
  ensure
    $stdout, $stderr = streams
  end

  config.around(:example, :instrumentation) do |example|
    Grape.config.instrumentation = true
    example.run
  ensure
    Grape.config.instrumentation = false
  end

  config.around(:example, :allow_undeclared_xml) do |example|
    Grape.config.allow_undeclared_xml = true
    Grape.deprecator.silence { example.run }
  ensure
    Grape.config.allow_undeclared_xml = false
  end

  # Enable flags like --only-failures and --next-failure
  config.example_status_persistence_file_path = '.rspec_status'
end
