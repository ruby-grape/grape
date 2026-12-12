# frozen_string_literal: true

module Grape
  class Endpoint
    # Immutable value object holding an endpoint's inputs, built by whatever
    # creates the endpoint (the +route+ and +mount+ DSL) and passed to
    # +Grape::Endpoint.new+. The endpoint reads it as +config+, and keeps its
    # public +options+ reader a plain Hash of its own for backwards
    # compatibility.
    Options = Data.define(:path, :http_methods, :api, :route_options, :app, :params, :requirements, :anchor) do
      # @param path [String, Array] the path to this endpoint, within the
      #   current scope; +'/'+ when empty.
      # @param http_methods [String, Array] which HTTP method(s) can be used to
      #   reach this endpoint.
      # @param api [Grape::API] the API this endpoint belongs to. Exposed as
      #   +Grape::Endpoint#api+.
      # @param route_options [Hash] the route description's other keys
      #   (+success+, +tags+, …) and any custom options given to the route.
      # @param app [#call, nil] the Rack app or Grape API mounted at this
      #   endpoint; +nil+ for a plain block endpoint. Exposed as
      #   {Grape::Endpoint#mounted_app}.
      # @param params [Hash] the declared params for this endpoint, keyed by
      #   name. Kept out of +route_options+.
      # @param requirements [Hash, nil] regular-expression constraints for
      #   named path params.
      # @param anchor [Boolean] whether the route anchors to the whole path.
      def initialize(path:, http_methods:, api:, route_options: {}, app: nil, params: {}, requirements: nil, anchor: true)
        # +Array()+ hands back the very Array it was given, so defaulting an
        # empty one by appending would append to the caller's Array — and raise
        # FrozenError on a frozen one. Build a new Array instead of growing
        # theirs: nothing about constructing an endpoint should be visible in
        # the path the caller passed in.
        paths = Array(path)
        super(
          path: paths.presence || ['/'],
          http_methods: Array(http_methods),
          api:, route_options:, app:, params:, requirements:, anchor:
        )
      end
    end
  end
end
