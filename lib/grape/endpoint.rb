# frozen_string_literal: true

module Grape
  # An Endpoint is the proxy scope in which all routing
  # blocks are executed. In other words, any methods
  # on the instance level of this class may be called
  # from inside a `get`, `post`, etc.
  class Endpoint
    extend Forwardable
    include Grape::DSL::Settings
    include Grape::DSL::Headers
    include Grape::DSL::InsideRoute

    # What the endpoint keeps of a request, it keeps in instance variables
    # named with a leading underscore, as Rails' controllers do. A route
    # block, a filter and a helper run on the endpoint and share its instance
    # variables, so a +@status+ or +@stream+ of their own replaced the
    # endpoint's (#2139). +@env+ and +@request+ keep their names until 5.0, as
    # code reads them directly, so a route that sets either still replaces
    # Grape's.
    attr_reader :env, :request, :endpoints

    # Written out rather than delegated: the request path reads them, and a
    # +def_delegator+ method checks +defined?+ on every call.
    def inheritable_setting
      @_state.inheritable_setting
    end

    def options
      @_state.options
    end

    def source
      @_state.source
    end

    def options_route_enabled
      @_state.options_route_enabled
    end

    def options_route_enabled=(enabled)
      @_state = @_state.with(options_route_enabled: enabled)
    end

    def_delegators :request, :params, :headers, :cookies
    def_delegator :cookies, :response_cookies

    # The API (a +Grape::API+ instance) this endpoint belongs to.
    def_delegator :config, :api

    # The logger configured on the API this endpoint belongs to. Available
    # inside route handlers, +before+/+after+/+after_validation+/+finally+
    # filters, and +rescue_from+ blocks.
    def_delegator :api, :logger

    # The Rack app or Grape API mounted at this endpoint, or +nil+ for a plain
    # block endpoint. Prefer this over +options[:app]+, which is retained only
    # for backwards compatibility.
    def mounted_app
      config.app
    end

    # The paths this endpoint was declared at, relative to its {#namespace},
    # as an Array: the paths given to +route+, or for a mount the path
    # {#mounted_app} was mounted at.
    def path
      config.path
    end

    class << self
      def block_to_unbound_method(block)
        return unless block

        # In Ractor mode the block has to be isolated before it becomes a
        # method: Ruby refuses to call a method defined from an unshareable
        # Proc from another Ractor. A block that reads an outer variable
        # holding something unshareable cannot be isolated, and says so here,
        # as the API class loads, rather than on the first request.
        ::Ractor.make_shareable(block) if Grape.ractor?
        define_method :temp_unbound_method, block
        method = instance_method(:temp_unbound_method)
        remove_method :temp_unbound_method
        method
      end
    end

    # Create a new endpoint.
    # @param new_settings [InheritableSetting] settings to determine the params,
    #   validations, and other properties from.
    # @param http_methods [String or Array] which HTTP method(s) can be used to
    #   reach this endpoint.
    # @param path [String or Array] the path to this endpoint, within the
    #   current scope.
    # @param api [Grape::API] the API this endpoint belongs to. Exposed as
    #   {#api}.
    # @param app [#call, nil] the Rack app or Grape API mounted at this
    #   endpoint; +nil+ for a plain block endpoint. Exposed as {#mounted_app}.
    # @param params [Hash] the declared params for this endpoint, keyed by name.
    #   Kept out of +route_options+ and read via +config.params+.
    # @param requirements [Hash, nil] regular-expression constraints for named
    #   path params. Read via +config.requirements+.
    # @param anchor [Boolean] whether the route anchors to the whole path
    #   (default +true+). Read via +config.anchor+.
    # @param options [Hash] attributes of this endpoint, normalized into a
    #   +Grape::Endpoint::Options+ value object.
    # @option options route_options [Hash]
    # @note This happens at the time of API definition, so in this context the
    # endpoint does not know if it will be mounted under a different endpoint.
    # @yield a block defining what your API should do when this endpoint is hit
    def initialize(new_settings, http_methods:, path:, api:, app: nil, params: {}, requirements: nil, anchor: true, **options, &block)
      config = Options.new(http_methods:, path:, api:, app:, params:, requirements:, anchor:, **options)
      # +:app+ is still surfaced on the public options Hash for backwards
      # compatibility (e.g. grape-swagger); prefer the +mounted_app+ reader.
      options[:app] = app if app

      @_state = State.new(
        inheritable_setting: new_settings.point_in_time_copy_for_endpoint,
        options:,
        config:,
        source: self.class.block_to_unbound_method(block)
      )
      @endpoints = app.endpoints if app.respond_to?(:endpoints)
      # The live settings of the scope the route is declared in. The copy in
      # the State holds that scope's helpers, middleware, filters and rescue
      # handlers as they were at this line; these also hold the ones declared
      # further down, read once the API compiles.
      @scope_setting = new_settings
    end

    # Update our settings from a given parent settings instance. Used when
    # the endpoint's API is mounted under another one.
    # @param settings [Grape::Util::InheritableSetting]
    def inherit_settings(settings)
      inheritable_setting.inherit_route_params(settings)
      endpoints&.each { |e| e.inherit_settings(settings) }
    end

    def routes
      @routes ||= endpoints&.flat_map(&:routes) || to_routes
    end

    def reset_routes!
      endpoints&.each(&:reset_routes!)
      @namespace = nil
      @routes = nil
    end

    def mount_in(router)
      if endpoints
        compile!
        return endpoints.each { |e| e.mount_in(router) }
      end

      reset_routes!
      compile!
      append_routes_to(router)
    end

    def namespace
      @namespace ||= inheritable_setting.namespace_path
    end

    def call(env)
      @prototype.dup.call!(env)
    end

    def call!(env)
      env[Grape::Env::API_ENDPOINT] = self
      @env = env
      app = @_state.app
      # Checked here rather than in an instrument helper, as every request
      # comes through: the helper's frame and block cost as much again.
      return app.call(env) if Grape.ractor?
      return app.call(env) unless @_state.instrumentation && ActiveSupport::Notifications.notifier.listening?('endpoint_call.grape')

      instrument_call(app)
    end

    def ==(other)
      other.is_a?(self.class) &&
        config == other.config &&
        inheritable_setting == other.inheritable_setting
    end
    alias eql? ==

    # Mirrors #==. The class stays out: #== admits a subclass instance
    # through is_a?, and such a pair must hash alike. The block (#source) is
    # not part of either, matching the long-standing duplicate-route check in
    # DSL::Routing#route.
    def hash
      [config, inheritable_setting].hash
    end

    # The purpose of this override is solely for stripping internals when an error occurs while calling
    # an endpoint through an api. See https://github.com/ruby-grape/grape/issues/2398
    # Otherwise, it calls super.
    def inspect
      return super unless env

      "#{self.class} in '#{route.origin}' endpoint"
    end

    # Serve the request the endpoint's Rack stack was entered with: its
    # +before+ filters, its validations, the route block, its +after+ and
    # +finally+ filters, answered as a Rack triplet. The innermost app of that
    # stack calls it, so it expects #call! to have put the env in place first.
    def run
      instrument_run do
        @request = Grape::Request.new(env, build_params_with: @_state.build_params_with)
        callbacks = @_state.callbacks
        begin
          run_filters callbacks, :before if callbacks
          @_filter_phase = :before_passed

          response_object = env.key?(Grape::Env::GRAPE_ALLOWED_METHODS) ? answer_allowed_methods : validate_and_execute(callbacks)
          run_filters callbacks, :after if callbacks
          build_response_cookies
          rack_triplet(response_object)
        ensure
          run_filters callbacks, :finally if callbacks
        end
      end
    end

    protected

    def execute
      source = @_state.source
      return unless source

      instrument_render do
        source.bind_call(self)
      end
    end

    # Undeclared params are looked for once the validators have run, so that a
    # +JSON+ param sent as a String is looked into as the Hash it is coerced to.
    def run_validators(request:)
      validators = @_state.inheritable_setting.route_validations
      validation_exceptions = validation_exceptions_from(validators, request) unless validators.empty?
      undeclared = @_state.undeclared_params&.errors(request, validation_exceptions)
      validation_exceptions = [*validation_exceptions, *undeclared] if undeclared

      raise Grape::Exceptions::ValidationErrors.new(exceptions: validation_exceptions, headers: header) if validation_exceptions
    end

    # An endpoint with filters still has none in most of its five phases, so
    # an empty phase returns before it is instrumented.
    def run_filters(callbacks, type)
      filters = callbacks[type]
      return if filters.empty?

      instrument_run_filters(filters, type) do
        filters.each { |filter| instance_eval(&filter) }
      end
    end

    def config
      @_state.config
    end

    def options?
      options_route_enabled && env[Rack::REQUEST_METHOD] == Rack::OPTIONS
    end

    # Makes an +allocate+d endpoint the prototype #build_prototype answers:
    # +state+, and the ivars a request sets, in place so that every copy
    # starts with the same shape.
    #
    # With the +@env+, +@request+ and +@_header+ a request adds, a copy holds
    # 8 ivars, all that an 80-byte object slot embeds. A ninth moves every
    # copy to a 160-byte slot, so one +@_filter_phase+ answers both
    # #before_filter_passed? and #running_before_validation?, and +@env+ and
    # +@request+ are not kept as +@_env+ and +@_request+ as well until 5.0.
    def become_prototype(state)
      @_state = state
      @_status = nil
      @_stream = nil
      @_body = nil
      @_filter_phase = :before
      self
    end

    private

    def before_filter_passed?
      @_filter_phase != :before
    end

    def running_before_validation?
      @_filter_phase == :before_validation
    end

    # What #declared filters params by. Named so that no helper is likely to
    # take its place: a helper overrides any method of the endpoint.
    def compiled_declared_params
      @_state.declared_params
    end

    # The answer of an allowed-methods route, which the router hands a request
    # for a method its path has no route for: the Allow header, with a 204 to an
    # auto-OPTIONS and a 405 to anything else.
    def answer_allowed_methods
      header['allow'] = env[Grape::Env::GRAPE_ALLOWED_METHODS].join(', ')
      raise Grape::Exceptions::MethodNotAllowed.new(header) unless options?

      status 204
      ''
    end

    def validation_exceptions_from(validators, request)
      validation_exceptions = nil

      Grape::Validations::ParamScopeTracker.track do
        instrument_run_validators(validators, request) do
          validators.each do |validator|
            validator.validate(request)
          rescue Grape::Exceptions::Validation, Grape::Exceptions::ValidationArrayErrors => e
            (validation_exceptions ||= []) << e
            break if validator.fail_fast?
          end
        end
      end

      validation_exceptions
    end

    # The route block's value, run once the params are validated between the
    # +before_validation+ and +after_validation+ filters.
    def validate_and_execute(callbacks)
      run_before_validation_filters(callbacks) if callbacks
      run_validators(request:)
      run_filters callbacks, :after_validation if callbacks
      execute
    end

    # Remove in 5.0, when #declared raises in a +before_validation+ filter as
    # it does in a +before+ one. Only while those filters run: a +finally+
    # filter, or an +OPTIONS+ request that never validates, isn't one.
    def run_before_validation_filters(callbacks)
      @_filter_phase = :before_validation
      run_filters callbacks, :before_validation
    ensure
      @_filter_phase = :before_passed
    end

    # The response #run answers with, its body +route_value+ unless the
    # endpoint set a body or a stream itself.
    def rack_triplet(route_value)
      # status verifies body presence when DELETE
      @_body ||= route_value

      # The body commonly is an Array of Strings, the application instance itself, or a Stream-like object
      response_body = stream || [body]

      [status, header, response_body]
    end

    # Instrument helpers. Each guards on +listening?+ so that with no subscriber
    # the payload Hash and notification machinery are skipped and the block runs
    # directly (no added allocations); the block is forwarded anonymously so
    # nothing is allocated unless a subscriber is present. With
    # +Grape.config.instrumentation+ off, the guard skips +listening?+ too:
    # asking it costs a request about six method calls per event.
    #
    # +endpoint_call.grape+ wraps the endpoint's whole Rack stack, so its
    # +response+ is the one the client gets, after +rescue_from+ and the
    # formatter. +endpoint_run.grape+ stays inside the stack: it ends before
    # an exception is rescued, which is what lets it report that exception.
    # #call! checks for a subscriber before calling this.
    def instrument_call(app)
      ActiveSupport::Notifications.instrument('endpoint_call.grape', endpoint: self, env:) do |payload|
        payload[:response] = app.call(env)
      end
    end

    def instrument_run(&)
      return yield if Grape.ractor?
      return yield unless @_state.instrumentation && ActiveSupport::Notifications.notifier.listening?('endpoint_run.grape')

      ActiveSupport::Notifications.instrument('endpoint_run.grape', endpoint: self, env:, &)
    end

    def instrument_render(&)
      return yield if Grape.ractor?
      return yield unless @_state.instrumentation && ActiveSupport::Notifications.notifier.listening?('endpoint_render.grape')

      ActiveSupport::Notifications.instrument('endpoint_render.grape', endpoint: self, &)
    end

    def instrument_run_validators(validators, request, &)
      return yield if Grape.ractor?
      return yield unless @_state.instrumentation && ActiveSupport::Notifications.notifier.listening?('endpoint_run_validators.grape')

      # The validators themselves, without the scope each runs in.
      validators = validators.map { |entry| entry.is_a?(Grape::Validations::ScopedValidator) ? entry.validator : entry }
      ActiveSupport::Notifications.instrument('endpoint_run_validators.grape', endpoint: self, validators:, request:, &)
    end

    def instrument_run_filters(filters, type, &)
      return yield if Grape.ractor?
      return yield unless @_state.instrumentation && ActiveSupport::Notifications.notifier.listening?('endpoint_run_filters.grape')

      ActiveSupport::Notifications.instrument('endpoint_run_filters.grape', endpoint: self, filters:, type:, &)
    end

    def compile!
      raise_on_unresolved_named_param
      app = config.app || build_rack_stack
      warn_unauthenticated_mounted_app
      warn_registered_below_mount
      @_state = @_state.with(
        app:,
        callbacks: build_callbacks,
        build_params_with: inheritable_setting.build_params_with,
        undeclared_params: build_undeclared_params,
        declared_params: build_declared_params,
        instrumentation: Grape.config[:instrumentation]
      )
      @prototype = build_prototype(build_helpers)
    end

    # A mount answers through the endpoints of the API it mounts, whose own
    # scopes hang off this one, so only a route warns.
    def build_rack_stack
      RegistrationsBelowWarning.call(routes:, above: inheritable_setting, scope: @scope_setting)
      SettingsAfterNamespaceWarning.call(routes:, setting: inheritable_setting)
      RackStack.build(inheritable_setting, scope: @scope_setting)
    end

    # Every filter of the route's scope, wherever it was declared in it, and
    # of the scopes around it. nil when no phase has a filter -- most
    # endpoints -- so that #run skips all five on one read.
    def build_callbacks
      callbacks = @scope_setting.callbacks
      return if callbacks.each_value.all?(&:empty?)

      callbacks.freeze
    end

    # A +use+ whose name neither the API nor the scopes it is mounted in
    # define (see DSL::Parameters#use).
    def raise_on_unresolved_named_param
      unresolved = inheritable_setting.route_setting(:unresolved_named_param)
      raise "Params :#{unresolved} not found!" if unresolved
    end

    def build_undeclared_params
      return if Grape.config[:allow_undeclared_params]

      Grape::Validations::UndeclaredParams.new(
        declared_params: inheritable_setting.route_declared_params,
        contract_key_maps: inheritable_setting.contract_key_maps,
        path_params: routes.flat_map { |route| route.pattern.to_regexp.names }
      )
    end

    def build_declared_params
      setting = inheritable_setting
      Grape::DeclaredParams.new(
        declared_params: setting.route_declared_params,
        own_declared_params: setting.declared_params.last,
        route_params: config.params,
        renamed_params: setting.route_renamed_params,
        contract_key_maps: setting.contract_key_maps
      )
    end

    # The object each request is copied from: this endpoint's State, and none
    # of the route-building state (+@prototype+, +@endpoints+, +@namespace+,
    # +@routes+) the request path never reads.
    #
    # Ruby sizes a new object by the most instance variables any object of its
    # class has held. A copy holds the State and the seven ivars a request
    # sets, which fits an 80-byte slot until a route block or a helper sets one
    # of its own; carrying the route-building state as well, it took 320. The
    # endpoint itself counts too when there are no helpers, both being a
    # Grape::Endpoint, and it holds at most six.
    #
    # Helpers reach an endpoint by module inclusion, and +Object#dup+ does not
    # carry a singleton class over — so including them on the per-request copy
    # meant giving every request a brand-new singleton class, whose method
    # cache then started cold for the helpers, the route block and every DSL
    # method the endpoint answers. Include them once into a subclass owned by
    # this endpoint instead, and hand its State to an instance of it: the
    # per-request copy already answers to the helpers, against a class that
    # has been warm since boot. It also keeps request handling free of class
    # mutation.
    #
    # +allocate+ rather than +new+ because the constructor builds an endpoint
    # from the DSL's arguments — a fresh settings copy, a fresh +config+,
    # another +block_to_unbound_method+ — and would still not hold what
    # +compile!+ has just computed, while the State already holds all of it.
    def build_prototype(helpers)
      (helpers ? helpers_class(helpers) : self.class).allocate.become_prototype(@_state)
    end

    def helpers_class(helpers)
      klass = Class.new(self.class)
      # Anonymous classes answer nil to +name+ and render as a bare address,
      # which would reach anything that reports on the endpoint — +inspect+
      # here, a logger or an error tracker elsewhere. The annotation is what
      # +set_temporary_name+ is for; a plain constant path is rejected, which
      # is right, since this class is not reachable under that name.
      klass.set_temporary_name("#{self.class}(helpers)")
      klass.include(helpers)
    end

    # Each route, and after a GET route the HEAD route it also answers unless
    # the API declared +do_not_route_head!+.
    def append_routes_to(router)
      routes.each do |route|
        router.append(route.apply(self))
        next if inheritable_setting.do_not_route_head? || route.request_method != Rack::GET

        router.append(route.to_head.apply(self))
      end
    end

    def to_routes
      patterns = route_patterns
      route_options = config.route_options
      attributes = route_attributes

      config.http_methods.flat_map do |method|
        patterns.map { |pattern| Grape::Router::Route.new(self, method, pattern, route_options, **attributes) }
      end
    end

    # The pattern of each of the endpoint's paths, shared by the routes of
    # every method it answers, as a HEAD route shares its GET route's.
    def route_patterns
      path_settings = inheritable_setting.path_settings
      params = config.params
      version = prepare_version
      requirements = prepare_routes_requirements
      anchor = config.anchor

      config.path.map do |path|
        Grape::Router::Pattern.build(
          path:,
          namespace:,
          settings: path_settings,
          anchor:,
          params:,
          version:,
          requirements:
        )
      end
    end

    # What every route of the endpoint is built with besides its method,
    # pattern and options, read once for all of them.
    def route_attributes
      setting = inheritable_setting
      { forward_match: bare_rack_app?, params: config.params, namespace:, prefix: setting.root_prefix, settings: setting.route_settings }
    end

    # True when a bare Rack app (anything that isn't a Grape app) is mounted at
    # this endpoint. Such an app is called directly and matched by path prefix
    # rather than an anchored route.
    def bare_rack_app?
      config.app && !config.app.is_a?(Grape::Mountable)
    end

    def prepare_routes_requirements
      namespace_requirements = inheritable_setting.namespace_requirements
      route_requirements = config.requirements
      namespace_requirements << route_requirements if route_requirements
      {}.merge!(*namespace_requirements)
    end

    def prepare_version
      namespace_inheritable_version = inheritable_setting.version
      return if namespace_inheritable_version.nil? || namespace_inheritable_version.empty?

      namespace_inheritable_version.length == 1 ? namespace_inheritable_version.first : namespace_inheritable_version
    end

    # Every helper of the route's scope, wherever it was declared in it, and
    # of the scopes around it.
    def build_helpers
      helpers = @scope_setting.helpers
      return if helpers.empty?

      composed = Module.new { helpers.each { |mod_to_include| include mod_to_include } }
      RedefinedHelpersWarning.call(routes:, above: inheritable_setting.helpers, helpers:, composed:)
      composed
    end

    # A bare Rack app mounted with +mount+ is called directly (see +compile!+):
    # it does not go through RackStack, so the API's authentication
    # middleware never runs and the mount is reachable unauthenticated. Mounted
    # Grape APIs are unaffected because they rebuild their own stack from the
    # inherited settings. Warn so this bypass isn't silent.
    def warn_unauthenticated_mounted_app
      return unless bare_rack_app?
      return unless @scope_setting.auth

      warn "Grape: #{config.app} is mounted under an API that declares authentication, but authentication " \
           'middleware does not wrap mounted Rack applications. Requests to this mount are not authenticated by Grape.'
    end

    # A mounted Grape API answers through its own endpoints, so the mount
    # names their routes when the namespace it is in registered something
    # below it (see Util::MountScope). The API's scopes hang off the mount
    # scope, past the copies of what its superclasses declare, and the mount
    # scope off the scopes of the API mounting it.
    def warn_registered_below_mount
      return unless endpoints

      mounting = config.api.top_level_setting
      scope = @scope_setting.parent
      scope = scope.parent until scope.nil? || scope.equal?(mounting) || scope.is_a?(Grape::Util::MountScope)
      RegistrationsBelowWarning.call_for_mount(routes:, mount_scope: scope) if scope.is_a?(Grape::Util::MountScope)
    end

    def build_response_cookies
      return unless request.cookies?

      response_cookies do |name, value|
        cookie_value = value.is_a?(Hash) ? value : { value: }
        Rack::Utils.set_cookie_header! header, name, cookie_value
      end
    end
  end
end
