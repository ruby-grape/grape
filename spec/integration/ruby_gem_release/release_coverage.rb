# frozen_string_literal: true

# What a release spec's project loads as its tasks/release.rb. Each release
# step runs as a rake process of its own, which SimpleCov in the spec process
# doesn't measure, so this starts SimpleCov in that process before it loads
# Grape's tasks/release.rb. Under the spec run's command name and
# SIMPLECOV_RUN_ID, its result is combined into the spec run's entry of
# coverage/.resultset.json, the one Coveralls reads, rather than stored as an
# entry of its own.
require 'simplecov'

SimpleCov.root(File.expand_path('../../..', __dir__))
load File.join(SimpleCov.root, '.simplecov')
SimpleCov.command_name(ENV.fetch('RELEASE_SPEC_COMMAND_NAME'))
SimpleCov.print_errors(false)
SimpleCov.formatter(SimpleCov::Formatter::SimpleFormatter)
SimpleCov.minimum_coverage(0)
SimpleCov.start

require_relative '../../../tasks/release'
