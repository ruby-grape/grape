# frozen_string_literal: true

# Version-agnostic Grape APIs used by version_throughput benchmark. Kept tiny
# and using only DSL surface that's been stable since Grape 3.3.5, so the same
# script can be exec'd against 3.3.5 ... master without changes.
require 'grape'

# Measure Grape's own request path: no Rack::Lint around each API, and no
# asking ActiveSupport whether anyone listens to notifications nothing here
# subscribes to. Releases before 4.2.0 have no instrumentation setting and
# keep asking. bench.rb records the configuration each pass ran with.
Grape.config.lint = false
Grape.config.instrumentation = false if Grape.settings.key?(:instrumentation)

class StaticRouteBenchAPI < Grape::API
  prefix :api
  format :json
  version 'v1', using: :path

  get '/hello' do
    { hello: 'world' }
  end
end

class ParameterizedRouteBenchAPI < Grape::API
  prefix :api
  format :json
  version 'v1', using: :path

  get '/hello/:id' do
    { hello: 'world' }
  end
end

class ManyStaticRoutesBenchAPI < Grape::API
  ROUTE_COUNT = 200

  prefix :api
  format :json
  version 'v1', using: :path

  ROUTE_COUNT.times do |index|
    get "/resource#{index}" do
      { hello: 'world' }
    end
  end
end

class ManyParameterizedRoutesBenchAPI < Grape::API
  ROUTE_COUNT = 200

  prefix :api
  format :json
  version 'v1', using: :path

  ROUTE_COUNT.times do |index|
    get "/resource#{index}/:id" do
      { hello: 'world' }
    end
  end
end
