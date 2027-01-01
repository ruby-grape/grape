# frozen_string_literal: true

module Grape
  class API
    # The API Instance class, is the engine behind Grape::API. Each class that inherits
    # from this will represent a different API instance
    class Instance
      # Marks this and every mounted instance as a mountable Grape app (see Grape::Mountable).
      extend Grape::Mountable
      extend Grape::DSL::Settings
      extend Grape::DSL::Desc
      extend Grape::DSL::Validations
      extend Grape::DSL::Callbacks
      extend Grape::DSL::Logger
      extend Grape::DSL::Middleware
      extend Grape::DSL::RequestResponse
      extend Grape::DSL::Routing
      extend Grape::DSL::Mounting
      extend Grape::DSL::Versioning
      extend Grape::DSL::Helpers
      extend Grape::Middleware::Auth::DSL

      Boolean = Grape::API::Boolean

      class << self
        attr_accessor :configuration

        def to_s
          @base&.to_s || super
        end

        attr_reader :base

        # The API this instance was built to be mounted in, set before its
        # setup is replayed (see Grape::API.mount_instance), so that an API
        # mounted during that replay already knows every API it ends up in.
        # nil for an API's base instance.
        attr_accessor :mounted_in

        def base=(grape_api)
          @base = grape_api
          grape_api.instances << self
        end

        def base_instance?
          self == @base.base_instance
        end

        # A class-level lock to ensure the API is not compiled by multiple
        # threads simultaneously within the same process. Re-entrant, because
        # Grape::API.served_instance builds under it, and a build can compile.
        LOCK = Monitor.new

        # Clears all defined routes, endpoints, etc., on this API.
        def reset!
          reset_endpoints!
          reset_routes!
          reset_validations!
        end

        # This is the interface point between Rack and Grape; it accepts a request
        # from Rack and ultimately returns an array of three values: the status,
        # the headers, and the body. See [the rack specification]
        # (http://www.rubydoc.info/github/rack/rack/master/file/SPEC) for more.
        def call(env)
          compile!.call(env)
        end

        # Returns the compiled instance, so callers serve the one they
        # compiled rather than re-reading @instance — +change!+ can nil it
        # between the two reads (see #call / #recognize_path).
        def compile!
          @instance || LOCK.synchronize { @instance ||= compile }
        end

        # Compiles the API and loads I18n's translations, which its first
        # request and its first error response would otherwise do. Meant for
        # boot, once the application's locale files are on +I18n.load_path+.
        #
        # @example
        #   Twitter::API.eager_load!
        def eager_load!
          load_i18n_translations
          compile!
        end

        # see Grape::Router#recognize_path
        def recognize_path(path)
          compile!.router.recognize_path(path)
        end

        # Compile this API and make the compiled app shareable, so that it can
        # be served from non-main Ractors -- the whole object graph behind it
        # is frozen, and so is the process-wide state a request reads (see
        # Grape::Util::Shareable).
        #
        # Nothing may be defined on the API, or configured on Grape, after
        # this: both answer a write with a FrozenError from here on. Returns
        # the API class it was called on, so a rackup file can
        # +run MyAPI.finalize!+.
        def finalize!
          raise Grape::Exceptions::RactorModeNotEnabled unless Grape.ractor?

          Grape::Util::Shareable.freeze_globals!
          ::Ractor.make_shareable(compile!)
          base || self
        end

        # Wipe the compiled API so we can recompile after changes were made.
        # The application may hold what was compiled, so it is kept, weakly,
        # for {.retire_compiled!} to reach.
        def change!
          (@discarded ||= Grape::Util::WeakList.new) << @instance if @instance
          @instance = nil
        end

        # Has what this API compiled, which the application may hold, serve
        # the API it was built for from now on (see Grape::API::ServedByApi).
        # Called when another instance takes over serving that API. A frozen
        # object cannot follow, and stays as it was compiled.
        def retire_compiled!
          change!
          @discarded&.each { |compiled| compiled.extend(Grape::API::ServedByApi) unless compiled.frozen? }
          @discarded = nil
        end

        # Copies again what the superclass declares, which this instance took
        # as it stood at the mount (see .superclass_settings_onto). Called by
        # Grape::API.add_setup when the superclass declares something after
        # the mount, so that it reaches the mounted API as it reaches the API
        # served directly. Does nothing on an instance that was never mounted.
        def refresh_superclass_settings
          top_level_setting.inherit_from superclass_settings_onto(@mounted_scope) if @mounted_scope
        end

        protected

        def inherit_settings(other_settings)
          @mounted_scope = other_settings
          top_level_setting.inherit_from superclass_settings_onto(other_settings)

          # Propagate any inherited params down to our endpoints, and reset any
          # compiled routes.
          endpoints.each do |e|
            e.inherit_settings(top_level_setting)
            e.reset_routes!
          end

          reset_routes!
        end

        private

        # The lock is re-entrant. Without this, a middleware +initialize+ that calls its own API recurses.
        def compile
          raise "#{self} is being compiled: what runs then cannot compile or call it" if @compiling

          @compiling = true
          begin
            new
          ensure
            @compiling = false
          end
        end

        # A mounted API inherits what its superclass declares, then what the
        # scope it is mounted in does. Inheriting that scope alone dropped
        # everything the superclass declared: helpers, filters, middleware,
        # rescue_from, prefix, format. The superclass's settings are shared
        # with its other subclasses and mounts, so they are copied onto the
        # scope rather than re-parented, as they stand at the mount, and again
        # whenever the superclass declares something afterwards (see
        # .refresh_superclass_settings). The copy stops at a
        # superclass that an API this one is mounted in, however far out, also
        # inherits from: what that one declares already reaches it from there,
        # and would otherwise apply twice. Only classes can be the shared
        # superclass: a module prepended to one, such as an APM's
        # instrumentation, is among the ancestors too, holds no settings, and
        # every subclass is <= it.
        def superclass_settings_onto(mounted_scope)
          mounting = mounting_apis
          shared = superclass.ancestors.find { |klass| klass.is_a?(Class) && (klass == Grape::API::Instance || mounting.any? { |api| api <= klass }) }
          return mounted_scope if shared == superclass

          stop = shared.inheritable_setting unless shared == Grape::API::Instance
          copy_settings_onto(superclass.inheritable_setting, stop, mounted_scope)
        end

        # Runs the block with the DSL writing where what the superclass declares
        # reaches this instance: its top-level setting, below the copy of the
        # superclass's settings (see .superclass_settings_onto) and above the
        # scope its own routes were declared in, which go through it from
        # there. A subclass keeps what its superclass declares, not its routes
        # (see .inherited), so the routes, mounts and params the block declares
        # are dropped.
        def declare_as_superclass
          own = inheritable_setting
          declared = endpoints.size
          by_path = @endpoints_by_path.transform_values(&:dup)
          self.inheritable_setting = top_level_setting
          begin
            yield
          ensure
            self.inheritable_setting = own
            endpoints.slice!(declared..).each { |endpoint| release_mount_instance(endpoint.mounted_app) }
            @endpoints_by_path = by_path
            top_level_setting.reset_validations!
          end
        end

        # The base instance of each API this one is mounted in. An API that is
        # mounted or configured runs on an instance of its own, a sibling of
        # the base instance its subclasses inherit from, so comparing that one
        # would miss that an API mounts its own subclass. A bare
        # Grape::API::Instance has no API behind it, and stands for itself.
        def mounting_apis
          apis = []
          api = mounted_in
          while api
            apis << (api.base&.base_instance || api)
            api = api.mounted_in
          end
          apis
        end

        def copy_settings_onto(setting, stop, root)
          return root if setting.nil? || setting.equal?(stop)

          copy = setting.point_in_time_copy
          copy.inherit_from(copy_settings_onto(setting.parent, stop, root))
          copy
        end

        def inherited(subclass)
          super
          subclass.reset!
        end

        # A Simple backend is loaded the way its first lookup loads it: its
        # +eager_load!+ would also make every later +I18n.reload!+ load at
        # once, and raises on a LazyLoadable backend set to +lazy_load+. Any
        # other backend is eager loaded if it can be, or left to its first
        # lookup.
        def load_i18n_translations
          backend = I18n.backend
          return backend.translations(do_init: true) if backend.is_a?(I18n::Backend::Simple::Implementation)

          backend.eager_load! if backend.respond_to?(:eager_load!)
        end
      end

      attr_reader :router

      # Builds the routes from the defined endpoints, effectively compiling
      # this API into a usable form.
      def initialize
        @router = Router.new
        add_head_not_allowed_methods_and_options_methods
        self.class.endpoints.each do |endpoint|
          endpoint.mount_in(@router)
        end

        @router.compile!
        @router.freeze
        # Rack::Head and the tempfile reaper wrap the router once rather than
        # each endpoint's stack, so they also reach the router's own 404 and a
        # mounted Rack app's response, which go through no endpoint's stack.
        # Rack::Head strips the body of every HEAD response. The reaper closes
        # and unlinks the request's multipart tempfiles once the response is
        # closed. Around an endpoint, it would also do so when a route cascades
        # and the router closes that route's body, before the next route reads
        # the same upload. Rack::Lint goes outside both, where it sees the
        # response that is served.
        @app = Grape::Middleware::TempfileReaper.new(Rack::Head.new(@router))
        @app = Rack::Lint.new(@app) if lint?
        @cascade = self.class.cascade
      end

      # Handle a request. See Rack documentation for what `env` is.
      def call(env)
        response = @app.call(env)
        return response if @cascade

        headers = response[1]
        # A Rack::Headers folds case the way the copy below does, so it can
        # answer for it; any other Hash cannot, and still goes through the copy.
        return response if headers.is_a?(Rack::Headers) && !headers.key?('x-cascade')

        # +merge!+, not +merge+: the latter is a `dup` plus a `merge!`, so the
        # Header built on this line would be allocated only to be discarded.
        # The copy stays because +headers+ can come from a mounted Rack app,
        # which is free to hand back a frozen or shared Hash that the delete
        # below must not reach into.
        headers = Rack::Headers.new.merge!(headers)
        headers.delete('x-cascade')
        [response[0], headers, response[2]]
      end

      # Some requests may return a HTTP 404 error if grape cannot find a matching
      # route. In this case, Grape::Router adds a X-Cascade header to the response
      # and sets it to 'pass', indicating to grape's parents they should keep
      # looking for a matching route on other resources.
      #
      # In some applications (e.g. mounting grape on rails), one might need to trap
      # errors from reaching upstream. This is effectively done by unsetting
      # X-Cascade. Default :cascade is true.
      #
      # Resolved in the constructor rather than per request: answering it walks
      # the whole scope chain twice, and it reads the same settings the routes
      # were compiled and frozen from -- changing those has to go through
      # +change!+, which discards this instance.
      def cascade?
        @cascade
      end

      reset!

      private

      # For every resource add a 'OPTIONS' route that returns an HTTP 204 response
      # with a list of HTTP methods that can be called. Also add a route that
      # will return an HTTP 405 response for any HTTP method that the resource
      # cannot handle.
      def add_head_not_allowed_methods_and_options_methods
        # The paths we collected are prepared (cf. Path#prepare), so they
        # contain already versioning information when using path versioning.
        all_routes = self.class.endpoints.flat_map(&:routes)

        collect_route_config_per_pattern(all_routes)
      end

      def collect_route_config_per_pattern(all_routes)
        setting = self.class.inheritable_setting
        routes_by_regexp = all_routes.group_by(&:pattern_regexp)

        # Build the configuration from the collection of methods supported.
        routes_by_regexp.each_value do |routes|
          next if routes.any? { |route| route.request_method == '*' }

          associate_allowed_methods_route(routes, setting)
        end
      end

      # The route answering 405 and auto-OPTIONS for the path +routes+
      # share. Most of the configuration is taken from the last endpoint.
      def associate_allowed_methods_route(routes, setting)
        last_route = routes.last
        allowed_methods = allowed_methods_for(routes, setting)

        allow_header = setting.do_not_route_options? ? allowed_methods : [Rack::OPTIONS] | allowed_methods
        last_route.app.options_route_enabled = true unless setting.do_not_route_options? || allowed_methods.include?(Rack::OPTIONS)

        route = Grape::Router::AllowedMethodsRoute.new(last_route.pattern, endpoint: last_route.app, allow_header:)
        @router.associate_routes(route)
      end

      # The methods +routes+ answer, with HEAD alongside GET unless the API
      # declared +do_not_route_head!+.
      def allowed_methods_for(routes, setting)
        allowed_methods = routes.map(&:request_method)
        return allowed_methods if setting.do_not_route_head? || !allowed_methods.include?(Rack::GET)

        allowed_methods | [Rack::HEAD]
      end

      # +lint!+ declared at the top of this API, or Grape.config.lint: one
      # Rack::Lint around the router then checks every response the API gives
      # -- an endpoint's, the 404 the router answers itself, a mounted Rack
      # app's -- exactly once. Linting inside each endpoint's stack instead
      # missed the last two, and wrapping a second Rack::Lint around those
      # breaks a middleware that calls +to_ary+ on the body, as Rack::ETag does.
      # Called once, from the constructor.
      def lint?
        self.class.inheritable_setting.lint? || Grape.config[:lint]
      end
    end
  end
end
