# frozen_string_literal: true

require 'grape'
require 'grape-entity'
require 'grape-swagger'
require 'mime/types'
require 'ostruct'
require 'rack/cors'

# Profile Grape's own request path: no Rack::Lint around the API, and no
# asking ActiveSupport whether anyone listens to notifications nothing here
# subscribes to. Both are read when the API compiles, so set before then.
Grape.config.lint = false
Grape.config.instrumentation = false

Dir[File.expand_path('api/*.rb', __dir__)].each { |file| require file }
require_relative 'app/api'
require_relative 'app/acme_app'

Acme::API.eager_load!

run Acme::App.instance
