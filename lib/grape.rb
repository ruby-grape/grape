# frozen_string_literal: true

require 'logger'
require 'monitor'
require 'active_support'
require 'active_support/core_ext/array/conversions' # to_xml
require 'active_support/core_ext/array/wrap'
require 'active_support/core_ext/hash/conversions' # to_xml
require 'active_support/core_ext/hash/deep_merge'
require 'active_support/core_ext/hash/deep_transform_values'
require 'active_support/core_ext/hash/indifferent_access' # nested_under_indifferent_access, required by HashWithIndifferentAccess.new
require 'active_support/hash_with_indifferent_access'
require 'active_support/core_ext/module/delegation' # delegate_missing_to
require 'active_support/core_ext/object/blank'
require 'active_support/core_ext/object/duplicable'
require 'active_support/core_ext/string/inflections' # demodulize, underscore
require 'active_support/deprecation'
require 'active_support/ordered_options'
require 'active_support/notifications'

require 'English'
require 'bigdecimal'
require 'date'
require 'dry-types'
require 'dry-configurable'
require 'forwardable'
require 'json'
require 'mustermann'
require 'mustermann/ast/pattern'
require 'rack'
require 'rack/auth/basic'
require 'rack/builder'
require 'rack/head'
require 'rack/headers'
require 'singleton'
require 'zeitwerk'

loader = Zeitwerk::Loader.for_gem
loader.inflector.inflect(
  'api' => 'API',
  'dsl' => 'DSL'
)
railtie = "#{__dir__}/grape/railtie.rb"
# Grape::Testing is a test-environment helper -- it extends Grape::Endpoint with
# `before_each` and prepends a hook to Grape::Endpoint#run. It is documented as
# opt-in (`require 'grape/testing'`), which eager loading quietly contradicted
# by installing it in every process.
testing = "#{__dir__}/grape/testing.rb"
loader.do_not_eager_load(railtie, testing)
loader.setup

I18n.load_path << File.expand_path('grape/locale/en.yml', __dir__)

module Grape
  # Grape reads its own settings with +Grape.config[:name]+: dry-configurable
  # answers the reader, +Grape.config.name+, from method_missing, which
  # allocates three objects a read.
  extend Dry::Configurable

  @ractor = false

  setting :param_builder, default: :hash_with_indifferent_access
  setting :lint, default: false
  setting :warn_on_helper_overrides, default: false
  # Let an error response that cannot be rendered propagate out of the
  # middleware stack instead of being answered with a failsafe 500.
  setting :raise_rendering_errors, default: false
  # Let an exception raised inside a `rescue_from` block propagate out of the
  # middleware stack instead of being redispatched.
  setting :raise_rescue_handler_errors, default: false
  # Hand an endpoint the params a request carries that it did not declare.
  # When false, such a request is answered 400. Grape 5.0 makes false the
  # default.
  setting :allow_undeclared_params, default: true
  # Publish Grape's ActiveSupport::Notifications events. When false, a request
  # skips asking whether anyone listens to each of them. Read when an API
  # compiles.
  setting :instrumentation, default: true

  # The HTTP QUERY method (RFC 10008): a safe, idempotent request whose content
  # carries the query. Rack has no constant for it yet, hence the literal.
  QUERY = 'QUERY'

  HTTP_SUPPORTED_METHODS = [
    Rack::GET,
    QUERY,
    Rack::POST,
    Rack::PUT,
    Rack::PATCH,
    Rack::DELETE,
    Rack::HEAD,
    Rack::OPTIONS
  ].freeze

  # Rack errors that should be rescued and wrapped as Grape::Exceptions::RequestError.
  # Rack::BadRequest is a marker module every Rack bad-request exception includes.
  RACK_ERRORS = [EOFError, Rack::BadRequest].freeze

  # The deprecation horizon is the version a deprecation announces as its
  # removal point, so it is the *next* major rather than the current one, and
  # it is derived from VERSION rather than written out. Written out, it went
  # stale: it said '2.0' from 2023 (#2353) through all of 2.x, 3.x and 4.x, so
  # a method deprecated through this deprecator announced a removal version
  # that had already shipped, and every custom `behavior` lambda -- how a Rails
  # app consumes deprecations -- was handed the same wrong number.
  # Ractor mode. A Grape API is defined and compiled in the main Ractor -- a
  # non-main one may not write a class instance variable at all, which is where
  # the DSL keeps everything -- and is then frozen whole and served from as
  # many Ractors as the application wants (see Grape::API::Instance.finalize!).
  #
  # This has to be on before the API classes load, because it decides how a
  # route block is turned into a method: Ruby refuses to call a method defined
  # from a Proc that is not shareable from another Ractor, so in this mode the
  # blocks are isolated as they are read. Turn it on in an initializer, above
  # the requires that define the API.
  #
  # Needs a Ruby that can make a Method object shareable, which is Ruby 4.0
  # and later; on an earlier one this raises rather than letting the failure
  # surface later, out of the middle of a frozen object graph.
  def self.ractor!
    raise Grape::Exceptions::RactorModeUnsupported unless Grape::Util::Shareable.supported?

    @ractor = true
  end

  def self.ractor?
    @ractor
  end

  def self.deprecator
    @deprecator ||= ActiveSupport::Deprecation.new("#{Gem::Version.new(VERSION).segments.first + 1}.0", 'Grape')
  end
end

# https://api.rubyonrails.org/classes/ActiveSupport/Deprecation.html
# adding Grape.deprecator to Rails App if any
require 'grape/railtie' if defined?(Rails::Railtie)
loader.eager_load
