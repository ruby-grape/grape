# frozen_string_literal: true

module Grape
  class Endpoint
    # Remove in 5.0, with Util::MountScope. Before 4.2.0 a route went through
    # only the middleware, filters and rescue handlers declared above it in
    # its scope, the ones its settings copy holds, and a mounted route only
    # those declared above the +mount+ in a namespace. Those declared below
    # either now reach it too, and for most of them nothing else would tell.
    module RegistrationsBelowWarning
      # The settings stores +use+ (and so +auth+), the callbacks and
      # +rescue_from+ each add an entry to on every call.
      STORE_KEYS = [:middleware, *Grape::Util::InheritableSetting::CALLBACK_STORE_KEYS.values, :rescue_options].freeze
      RESCUE_OPTIONS_KEYS = [:rescue_options].freeze

      module_function

      # +above+ is the route's settings copy, +scope+ the live settings of the
      # scope it was declared in.
      def call(routes:, above:, scope:)
        warn_below(routes, above, scope, 'it', 'the route') if scope.registered_after?(above, STORE_KEYS)
      end

      # +routes+ are those of a Grape API mounted in a namespace, as
      # +mount_scope+ (see DSL::Mounting#mount_scope).
      def call_for_mount(routes:, mount_scope:)
        above = mount_scope.settled
        scope = mount_scope.parent
        warn_below(routes, above, scope, 'its mount', 'the mount') if scope.registered_after?(above, STORE_KEYS)
      end

      def warn_below(routes, above, scope, below, declare_above)
        warn(
          "Grape: since 4.2.0, #{route_names(routes)} also goes through what is declared below #{below} in the same scope: " \
          "#{declared_below(above, scope).join(', ')} (see UPGRADING.md). " \
          "Declare those above #{declare_above}, or in a namespace holding only the routes they should cover."
        )
      end

      def route_names(routes)
        routes.map { |route| "#{route.request_method} #{route.origin}" }.uniq.join(', ')
      end

      # Both hold the stores of the scopes around the route, so the scope's
      # own registrations below the route are what +scope+ holds beyond
      # +above+.
      def declared_below(above, scope)
        names = middleware_below(above, scope) + filters_below(above, scope)
        # Every +rescue_from+ stacks its options, counted rather than compared:
        # two calls with the same options stack the same shared object.
        names << '`rescue_from`' if scope.registered_after?(above, RESCUE_OPTIONS_KEYS)
        names
      end

      def middleware_below(above, scope)
        scope.middleware.drop(above.middleware.size).map { |entry| middleware_name(*entry) }
      end

      def filters_below(above, scope)
        filters = above.callbacks
        scope.callbacks.filter_map { |phase, blocks| "`#{phase}`" if blocks.size > filters[phase].size }
      end

      def middleware_name(operation, middleware, options = nil, *)
        return "`auth :#{options[:type]}`" if middleware == Grape::Middleware::Auth::Base
        return "`use #{middleware}`" if operation == :use

        "`#{operation}`"
      end
    end
  end
end
