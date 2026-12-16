# frozen_string_literal: true

module Grape
  # The API class is the primary entry point for creating Grape APIs. Users
  # should subclass this class in order to build an API.
  class API
    # Marks this and every subclass as a mountable Grape app (see Grape::Mountable).
    extend Grape::Mountable

    # Class methods that we want to call on the API rather than on the API object.
    # +inherit_settings+ is protected on the base instance, and +.methods+ answers
    # protected methods too, so it has to be named here for {.override_all_methods!}
    # to leave it alone. +base+ is read on the API class itself whenever a mount
    # is refreshed, so recording it would refresh every mount below it again.
    NON_OVERRIDABLE = %i[
      base base= base_instance? call change! configuration compile! eager_load! inherit_settings mounted_in mounted_in=
      recognize_path refresh_superclass_settings reset! routes top_level_setting
    ].freeze

    # DSL methods that answer a setting when called with nothing to set -- no
    # argument, keyword or block -- and change none. Such a call is a read, and
    # is answered without being recorded: as a setup step it was replayed on
    # every mount and, like any step, refreshed every mount made before it,
    # which discards the compiled API, so a read after boot made the next
    # request recompile it. +helpers+ is left out: called bare it includes the
    # helpers in scope and calls +change!+ itself.
    SETTING_READERS = %i[
      auth cascade content_types default_error_formatter default_error_status default_format endpoints format
      group inheritable_setting logger middleware namespace prefix resource resources segment version versions
    ].freeze

    # DSL methods that read the setting named by their key when given nothing
    # else, and are answered unrecorded like SETTING_READERS.
    KEYED_SETTING_READERS = %i[global_setting namespace_setting route_setting].freeze

    Helpers = Grape::DSL::Helpers::BaseHelper

    Boolean = Class.new

    class << self
      extend Forwardable

      attr_accessor :base_instance, :instances

      delegate_missing_to :base_instance

      # Every NON_OVERRIDABLE name the base instance answers is forwarded here
      # rather than left to +delegate_missing_to+, which stays for the names
      # this list cannot know: anything defined on Grape::API::Instance after
      # an API class was created, since {.override_all_methods!} copies the
      # methods it finds at that moment.
      #
      # +inherit_settings+ is left out: it is protected on the base instance, so
      # a delegator would raise NoMethodError just as the missing one does.
      # +call+, +change!+ and +routes+ are written out below, and what compiles
      # or serves the API goes to {.served_instance}.
      def_delegators :base_instance, :configuration,
                     :base, :base=, :base_instance?, :mounted_in, :mounted_in=, :refresh_superclass_settings, :reset!, :top_level_setting
      def_delegators :served_instance, :new, :compile!, :eager_load!, :recognize_path

      # Guards building {.served_instance}, which the first requests race for.
      SERVED_LOCK = Mutex.new

      # The interface point between Rack and Grape; it accepts a request from
      # Rack and ultimately returns an array of three values: the status, the
      # headers, and the body. See [the rack specification]
      # (https://github.com/rack/rack/blob/main/SPEC.rdoc) for more.
      # NOTE: This will only be called on an API directly mounted on RACK
      #
      # Not delegated with the rest because it runs on every request, and a
      # Forwardable delegator checks its target with +defined?+ and forwards
      # through +...+ each time: about as much again as the call it makes.
      def call(env)
        (@served_instance || served_instance).call(env)
      end

      # The instance that answers Rack when this API is served itself rather
      # than mounted in another one.
      #
      # That is the base instance, unless it left steps out. A step that reads
      # +configuration+ at class level, such as
      # <tt>http_basic(realm: configuration[:realm])</tt>, and a +mounted+ or
      # +given+ block, wait for a mount to supply the configuration, so the
      # base instance never runs them. Serving it would serve the API without
      # them: without its authentication, in that example. An API with such
      # steps is served from an instance built the way a mount builds one, from
      # its configuration as it stands when first compiled or served.
      #
      # So is an API whose superclass has such steps, which its base instance
      # does not inherit, and one whose configuration holds anything, since
      # its blocks may have read the configuration before it was set.
      def served_instance
        @served_instance || SERVED_LOCK.synchronize { @served_instance ||= resolve_served_instance }
      end

      # Discards what the instance serving this API compiled. It does not
      # decide which instance that is, since nothing is compiled or served
      # yet: the API can still be configured before its first request.
      def change!
        (@served_instance || @base_instance).change!
      end

      # The routes of the instance serving this API, which lists those the
      # base instance leaves out, such as <tt>get configuration[:path]</tt>.
      # Like {.change!}, it does not settle on the base instance: the API can
      # still be configured before its first request.
      def routes
        (@served_instance || (serve_base_instance? ? @base_instance : served_instance)).routes
      end

      # Initialize the instance variables on the remountable class, and the base_instance
      # an instance that will be used to create the set up but will not be mounted
      def initial_setup(base_instance_parent)
        @instances = []
        @setup = []
        @deferred_steps = []
        @base_parent = base_instance_parent
        @base_instance = mount_instance
      end

      # Redefines all methods so that are forwarded to add_setup and be recorded.
      # A read (see SETTING_READERS and KEYED_SETTING_READERS) is answered by
      # the last instance, which is where add_setup takes its answer from,
      # without being recorded.
      def override_all_methods!
        (base_instance.methods - Class.methods - NON_OVERRIDABLE).each do |method_override|
          define_singleton_method(method_override) do |*args, **kwargs, &block|
            step = { method: method_override, args:, kwargs:, block: }
            return replay_step_on(@instances.last, **step) if setting_read?(method_override, args, kwargs, block)

            add_setup(**step)
          end
        end
      end

      # Configure an API from the outside. If a block is given, it'll pass a
      # configuration hash to the block which you can use to configure your
      # API. If no block is given, returns the configuration hash.
      # The configuration set here is accessible from inside an API with
      # `configuration` as normal.
      def configure
        config = @base_instance.configuration
        return config unless block_given?

        yield config
        mark_deferred unless @setup.empty?
        self
      end

      # The remountable class can have a configuration hash to provide some dynamic class-level variables.
      # For instance, a description could be done using: `desc configuration[:description]` if it may vary
      # depending on where the endpoint is mounted. Use with care, if you find yourself using configuration
      # too much, you may actually want to provide a new API rather than remount it.
      def mount_instance(configuration: nil, named_params: nil, mounted_in: nil)
        build_instance(Grape::Util::EndpointConfiguration.new(configuration || {}), named_params:, mounted_in:)
      end

      # Has this API, and every API that subclasses it, served from an
      # instance built for the purpose (see {.served_instance}). Called by
      # the base instance when it leaves a +mounted+ or +given+ block unrun,
      # wherever that block is declared.
      def mark_deferred
        return if @deferred

        @deferred = true
        @served_instance = nil if @served_instance.equal?(@base_instance)
        subclasses.each(&:mark_deferred)
      end

      protected

      # The steps the base instances of this API and of its superclasses left
      # out, oldest first. An API that subclasses this one inherits from this
      # one's base instance, and so misses them. The walk stops at an API that
      # one of +mounting+, the APIs the instance is mounted in, also inherits
      # from: its steps already reach the instance from there.
      def deferred_steps(mounting)
        return [] if self == Grape::API || mounting.any? { |api| api <= self }

        superclass.deferred_steps(mounting) + @deferred_steps
      end

      # Marks this API, and every API it inherits from, as having a subclass
      # mounted somewhere, so that what it declares from then on is copied
      # again onto that mount (see .refresh_mounted_subclasses). Every other
      # API skips that walk.
      def subclass_mounted!
        return if @subclass_mounted || equal?(Grape::API)

        @subclass_mounted = true
        superclass.subclass_mounted!
      end

      private

      def build_instance(configuration, named_params: nil, mounted_in: nil)
        instance = Class.new(@base_parent)
        instance.configuration = configuration
        instance.base = self
        instance.mounted_in = mounted_in
        lend_named_params(instance, named_params) if named_params
        replay_inherited_deferred_steps_on(instance)
        replay_setup_on(instance)
        superclass.subclass_mounted! if mounted_in
        instance
      end

      # Runs what the superclasses' base instances left out (see
      # {.deferred_steps}), before this API's own setup. Not on this API's own
      # base instance, which is the one being built while there is none yet:
      # it has no configuration to run them with either.
      def replay_inherited_deferred_steps_on(instance)
        return unless @base_instance

        steps = superclass.deferred_steps(mounting_apis(instance))
        return if steps.empty?

        steps.each { |step| replay_step_on(instance, **step) }
        # A subclass keeps what its superclass declares, not its routes (see
        # Grape::API::Instance.inherited), whether or not they wait for a
        # configuration.
        instance.endpoints.each { |endpoint| instance.__send__(:release_mount_instance, endpoint.mounted_app) }
        instance.reset!
      end

      # The base instance, unless serving it would leave something out: a
      # step it did not run (see {.mark_deferred}), or a block that read the
      # configuration before it held what it holds now, however it was set.
      def resolve_served_instance
        return @base_instance if serve_base_instance?

        build_instance(@base_instance.configuration)
      end

      def serve_base_instance?
        !@deferred && @base_instance.configuration.evaluate.empty?
      end

      def mounting_apis(instance)
        apis = []
        mounting = instance.mounted_in
        while mounting
          apis << mounting.base if mounting.base
          mounting = mounting.mounted_in
        end
        apis
      end

      # The replay runs the API's +params+ blocks, whose +use+ looks its name
      # up there and then, before +mount+ hands the instance the settings of
      # the scope it is mounted in (see DSL::Mounting#mounted_setting). Until
      # then, that scope's named params sit between the instance and what it
      # inherits from its superclass, less the names the superclass defines,
      # which resolve as they did. Only the named params: the rest, such as a
      # +route_param+'s type, reaches the mounted routes when they are mounted.
      def lend_named_params(instance, named_params)
        setting = instance.top_level_setting
        inherited = setting.parent
        lender = Grape::Util::InheritableSetting.new
        lender.inherit_from(inherited)
        lender.add_named_params(named_params.except(*inherited&.named_params&.keys))
        setting.inherit_from(lender)
      end

      # When inherited, will create a list of all instances (times the API was mounted)
      # It will listen to the setup required to mount that endpoint, and replicate it on any new instance
      def inherited(api)
        super

        api.initial_setup(self == Grape::API ? Grape::API::Instance : @base_instance)
        api.override_all_methods!
        api.mark_deferred if @deferred
      end

      # Replays the set up to produce an API as defined in this class, can be called
      # on classes that inherit from Grape::API
      def replay_setup_on(instance)
        @setup.each do |setup_step|
          replay_step_on(instance, **setup_step)
        end
      end

      # Adds a new stage to the set up require to get a Grape::API up and running
      def add_setup(**step)
        @setup << step
        deferred = @deferred_steps.size
        last_response = nil
        @instances.each do |instance|
          last_response = replay_step_on(instance, **step)
        end

        refresh_mount_step if step[:method] != :mount
        if @subclass_mounted
          refresh_mounted_subclasses
          replay_on_mounted_subclasses(step) if @deferred_steps.size > deferred
        end
        last_response
      end

      # A subclass of +api+ mounted before this step holds a copy of what
      # +api+ declared up to its mount (see Grape::API::Instance.superclass_settings_onto).
      # Served directly, the subclass would see the step; mounted, it would
      # not, so each of its mounts, and of its own subclasses, copies again.
      def refresh_mounted_subclasses(api = self)
        api.subclasses.each do |subclass|
          subclass.instances.each(&:refresh_superclass_settings)
          refresh_mounted_subclasses(subclass)
        end
      end

      # A step the base instance left out (see .defer) reaches a subclass of
      # +api+ as the subclass is mounted (see .replay_inherited_deferred_steps_on).
      # A mount built before the step would go without it, so each mount of a
      # subclass, and of its own subclasses, runs it now, where it would have
      # run, unless an API it is mounted in inherits from this one too: the
      # step reaches it from there.
      def replay_on_mounted_subclasses(step, api = self)
        api.subclasses.each do |subclass|
          subclass.instances.select(&:mounted_in).each do |instance|
            next if mounting_apis(instance).any? { |mounting| mounting <= self }

            instance.__send__(:declare_as_superclass) { replay_step_on(instance, **step) }
          end
          replay_on_mounted_subclasses(step, subclass)
        end
      end

      # Updating all previously mounted classes in the case that new methods have been executed.
      def refresh_mount_step
        @setup.each do |setup_step|
          next if setup_step[:method] != :mount

          refresh_mount_step = setup_step.merge(method: :refresh_mounted_api)
          @setup << refresh_mount_step
          @instances.each do |instance|
            replay_step_on(instance, **refresh_mount_step)
          end
        end
      end

      def replay_step_on(instance, method:, args:, kwargs:, block:)
        return defer(method:, args:, kwargs:, block:) if skip_immediate_run?(instance, args, kwargs)

        eval_args = evaluate_arguments(instance.configuration, *args)
        eval_kwargs = kwargs.deep_transform_values { |v| evaluate_arguments(instance.configuration, v).first }
        response = instance.__send__(method, *eval_args, **eval_kwargs, &block)

        return defer(response, method:, args:, kwargs:, block:) if skip_immediate_run?(instance, [response], kwargs)

        evaluate_arguments(instance.configuration, response).first
      end

      # Keeps a step the base instance left out, or whose block it answered
      # unevaluated, for the APIs that subclass this one (see
      # {.deferred_steps}), and has this API served from another instance (see
      # {.served_instance}).
      def defer(response = nil, **step)
        @deferred_steps << step
        mark_deferred
        response
      end

      def setting_read?(method, args, kwargs, block)
        return false unless kwargs.empty? && block.nil?
        return args.empty? if SETTING_READERS.include?(method)

        KEYED_SETTING_READERS.include?(method) && args.size == 1
      end

      # Skips steps that contain arguments to be lazily executed (on re-mount time)
      def skip_immediate_run?(instance, args, kwargs)
        instance.base_instance? &&
          (any_lazy?(args) || args.any? { |arg| arg.is_a?(Hash) && any_lazy?(arg.values) } || any_lazy?(kwargs.values))
      end

      def any_lazy?(args)
        args.any?(Grape::Util::Lazy::Base)
      end

      def evaluate_arguments(configuration, *args)
        args.map do |argument|
          case argument
          when Grape::Util::Lazy::Base
            argument.evaluate_from(configuration)
          when Hash
            argument.transform_values { |value| evaluate_arguments(configuration, value).first }
          when Array
            evaluate_arguments(configuration, *argument)
          else
            argument
          end
        end
      end
    end
  end
end
