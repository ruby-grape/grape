# frozen_string_literal: true

module Grape
  module Middleware
    module Versioner
      # This middleware sets various version related rack environment variables
      # based on the request parameters and removes that parameter from the
      # request parameters for subsequent middleware and API.
      # If the version substring does not match any potential initialized
      # versions, a 404 error is thrown.
      # If no version is passed, none is set and the first matching route answers.
      #
      # Example: For a uri path
      #   /resource?apiver=v1
      #
      # The following rack env variable is set:
      #
      #   env['api.version'] => 'v1'
      class Param < Base
        attr_reader :parameter

        def initialize(app, **)
          super
          @parameter = version_options.parameter
        end

        def before
          potential_version = try_scrub(query_params[parameter])
          return if potential_version.blank?

          version_not_found! unless potential_version_match?(potential_version)
          env[Grape::Env::API_VERSION] = env[Rack::RACK_REQUEST_QUERY_HASH].delete(parameter)
        end
      end
    end
  end
end
