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
      recognize_path refresh_superclass_settings reset! retire_compiled! routes top_level_setting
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

    # The steps that mount an API, whose +with:+ is forwarded (see {.forwarded}).
    MOUNT_STEPS = %i[mount refresh_mounted_api].freeze

    # DSL methods that read the setting named by their key when given nothing
    # else, and are answered unrecorded like SETTING_READERS.
    KEYED_SETTING_READERS = %i[global_setting namespace_setting route_setting].freeze

    Helpers = Grape::DSL::Helpers::BaseHelper

    # The type of +true+ and +false+, neither of which is an instance of it.
    class Boolean
      VALUES = [true, false].freeze
      private_constant :VALUES

      # @param value [Object] the coerced value
      # @return [Boolean] whether it is +true+ or +false+
      def self.parsed?(value)
        VALUES.include?(value)
      end
    end

    # Serves the API as it stands, not as this object was compiled. Extended
    # onto what {Grape::API.new} returns, and onto a compiled object when
    # another instance takes over serving its API, as after a write to the
    # configuration that turns an access control on.
    module ServedByApi
      # Not through the API's +call+: an application can define its own, which
      # may be what runs this object.
      def call(env)
        self.class.base.served_instance.call(env)
      end
    end

    class << self
      extend Forwardable

      attr_accessor :base_instance, :instances

      # The values set on this API. Do not read them from the base instance:
      # <tt>get(mounted { ... })</tt> leaves one mount's +with:+ values there.
      attr_reader :configuration

      # Every NON_OVERRIDABLE name the base instance answers is forwarded here
      # rather than left to {.method_missing}, which stays for the names this
      # list cannot know: anything defined on Grape::API::Instance after an API
      # class was created, since {.override_all_methods!} copies the methods it
      # finds at that moment.
      #
      # +inherit_settings+ is left out: it is protected on the base instance, so
      # a delegator would raise NoMethodError just as the missing one does.
      # +call+, +change!+ and +routes+ are written out below, and what compiles
      # or serves the API goes to {.served_instance}.
      def_delegators :base_instance,
                     :base, :base=, :base_instance?, :mounted_in, :mounted_in=, :refresh_superclass_settings, :reset!, :top_level_setting
      def_delegators :served_instance, :compile!, :eager_load!, :recognize_path

      # {.served_instance} is built under the compile lock. A build compiles and
      # a compilation can build, so two locks could deadlock.
      SERVED_LOCK = Instance.singleton_class::LOCK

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

      # A compiled API, to +run+ or to mount as a Rack app. It hands each
      # request to this API (see ServedByApi), so it serves what a later write
      # to the configuration changes, as the API does.
      def new(...)
        served_instance.new(...).extend(ServedByApi)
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
      #
      # When that instance cannot be built, lists the base instance's routes
      # and warns, without repeating its last warning. It builds again on the
      # next call.
      def routes
        return (@served_instance || @base_instance).routes if @served_instance || serve_base_instance?

        SERVED_LOCK.synchronize do
          next @base_instance.routes if @building

          served_instance.routes
        rescue StandardError => e
          warning = "Grape: #{self}.routes lists the routes declared without a configuration, because the API cannot be served by itself: #{e.class}: #{e.message}"
          warn warning unless @routes_warning == warning
          @routes_warning = warning
          @base_instance.routes
        end
      end

      # Initialize the instance variables on the remountable class, and the base_instance
      # an instance that will be used to create the set up but will not be mounted
      def initial_setup(base_instance_parent)
        @instances = Grape::Util::WeakList.new
        @setup = []
        @deferred_steps = []
        @base_parent = base_instance_parent
        @configuration = Grape::Util::EndpointConfiguration.new({}, method(:write_configuration_key))
        @base_instance = build_instance
      end

      # Redefines all methods so that are forwarded to add_setup and be recorded
      # (see {.record_call}).
      def override_all_methods!
        (base_instance.methods - Class.methods - NON_OVERRIDABLE).each do |method_override|
          define_singleton_method(method_override) do |*args, **kwargs, &block|
            record_call(method_override, args, kwargs, block)
          end
        end
      end

      # Configure an API from the outside. If a block is given, it'll pass a
      # configuration hash to the block which you can use to configure your
      # API. If no block is given, returns the configuration hash.
      # The configuration set here is accessible from inside an API with
      # `configuration` as normal.
      #
      # Every mount and subclass of this API reads these values. A mount's
      # +with:+ replaces them. The next request reads a new value.
      def configure
        return @configuration unless block_given?

        write_configuration { yield @configuration }
        self
      end

      # The remountable class can have a configuration hash to provide some dynamic class-level variables.
      # For instance, a description could be done using: `desc configuration[:description]` if it may vary
      # depending on where the endpoint is mounted. Use with care, if you find yourself using configuration
      # too much, you may actually want to provide a new API rather than remount it.
      def mount_instance(configuration: nil, named_params: nil, mounted_in: nil)
        build_instance(configuration || {}, named_params:, mounted_in:)
      end

      # Has this API, and every API that subclasses it, served from an
      # instance built for the purpose (see {.served_instance}). Called by
      # the base instance when it leaves a +mounted+ or +given+ block unrun,
      # wherever that block is declared.
      def mark_deferred
        return if @deferred

        @deferred = true
        discard_served_instance if @served_instance.equal?(@base_instance)
        subclasses.each(&:mark_deferred)
      end

      protected

      # The values set on the superclasses, then those set on this API.
      def configured
        return ActiveSupport::HashWithIndifferentAccess.new if equal?(Grape::API)

        superclass.configured.merge!(@configuration.evaluate)
      end

      # The next request builds a new {.served_instance}. Call with SERVED_LOCK held.
      def discard_served_instance
        served = @served_instance
        @served_instance = nil
        return if served.nil?

        served.retire_compiled!
        served.__send__(:release_mount_instance, served) unless served.equal?(@base_instance)
      end

      # {.configured}, then +with+. Copies Hashes and Arrays: a write in one instance must not reach another.
      def instance_configuration(with = {})
        configured = self.configured
        return Grape::Util::EndpointConfiguration.new(with) if configured.empty?

        Grape::Util::EndpointConfiguration.new(Grape::Util::DeepCopyContainers.call(configured.merge!(with)))
      end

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

      # The instance joins +instances+ before it copies the configuration. A write
      # made after the copy then finds the instance, and discards what holds it.
      def build_instance(with = {}, named_params: nil, mounted_in: nil)
        instance = Class.new(@base_parent)
        instance.mounted_in = mounted_in
        instance.base = self
        instance.configuration = instance_configuration(with)
        lend_named_params(instance, named_params) if named_params
        replay_inherited_deferred_steps_on(instance)
        replay_setup_on(instance)
        superclass.subclass_mounted! if mounted_in
        built = instance
      ensure
        # Without this, an instance whose setup raised stays in +instances+.
        instance.__send__(:release_mount_instance, instance) unless built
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
        if serve_base_instance?
          # Assigned before the second look, which sees a write made since the first.
          @served_instance = @base_instance
          return @base_instance if serve_base_instance?

          @served_instance = nil
        end
        # The lock is re-entrant. Without this, a +mounted+ block that calls its own API recurses.
        raise "#{self} is being built: one of its declarations cannot compile, call or instantiate it" if @building

        @building = true
        begin
          build_instance
        ensure
          @building = false
        end
      end

      def serve_base_instance?
        !@deferred && configured.empty?
      end

      # Runs <tt>configuration[key] = value</tt>, given as a block. A
      # Grape::API::Instance has no setup recorded, so {.rebuild_configured}
      # cannot rebuild it: the write would leave it serving the API as it was
      # mounted, perhaps without an access control. Refused here, the write
      # changes nothing.
      def write_configuration_key(&)
        refused = under_served_lock { unrebuildable_mount_error }
        raise refused if refused

        write_configuration(&)
      end

      # Runs the block, which writes to the configuration, then applies what
      # it wrote, also when it raises.
      def write_configuration
        before = configuration_copy
        raised = false
        begin
          yield
        rescue Exception # rubocop:disable Lint/RescueException -- raised again: only tells a block that raised from one that left with break or return
          raised = true
          raise
        ensure
          refused = apply_configuration(before)
          # Also when the block left with +break+ or +return+, which would skip a raise after it.
          raise refused if refused && !raised
        end
      end

      # A mount keeps the configuration it was built with, so every API that
      # mounts this one or a subclass is rebuilt. An API written to never
      # serves its base instance again: its +namespace+ blocks ran with the
      # old values.
      #
      # Looks for a Grape::API::Instance now that the write is made: one can
      # have mounted the API since {.write_configuration_key} looked, and a
      # +configure+ block can write past it, as
      # <tt>config.evaluate[:key] = value</tt> does. The configuration then
      # goes back to +before+, what it held before the write.
      #
      # @return [Grape::Exceptions::ConfigureAfterInstanceMount, nil] the refusal to raise.
      def apply_configuration(before)
        mark_deferred
        under_served_lock do
          refused = unrebuildable_mount_error unless before == @configuration.evaluate
          @configuration.evaluate.replace(before) if refused
          rebuild_configured
          refused
        end
      end

      def configuration_copy
        Grape::Util::DeepCopyContainers.call(@configuration.evaluate)
      end

      # No lock while only base instances exist: a build that autoloads this class holds it.
      def under_served_lock(&)
        return yield unless built?

        SERVED_LOCK.synchronize(&)
      end

      # A mount counts for as long as it is alive, which it is while anything
      # can serve it: {.instances} does not keep it.
      #
      # @return [Grape::Exceptions::ConfigureAfterInstanceMount, nil] for the
      #   first Grape::API::Instance found to hold a mount of +api+ or a subclass.
      def unrebuildable_mount_error(api = self)
        # A subclass that another thread is still defining has no instances yet.
        return unless api.base_instance

        api.instances.each do |instance|
          mounted, mounting = instance_mount_of(instance)
          return Grape::Exceptions::ConfigureAfterInstanceMount.new(self, mounted.base || mounted, mounting) if mounting
        end
        api.subclasses.lazy.filter_map { |subclass| unrebuildable_mount_error(subclass) }.first
      end

      # @return [Array] what the Grape::API::Instance that +instance+ ends up
      #   in mounted, and that Instance, which is nil when there is none.
      def instance_mount_of(instance)
        mounted = instance
        mounting = mounted.mounted_in
        while mounting&.base
          mounted = mounting
          mounting = mounting.mounted_in
        end
        [mounted, mounting]
      end

      # Whether +api+ or a subclass has an instance other than its base instance.
      def built?(api = self)
        api.instances.to_a.size > 1 || api.subclasses.any? { |subclass| built?(subclass) }
      end

      def rebuild_configured(api = self)
        # A subclass that another thread is still defining has no base instance yet.
        return unless api.base_instance

        api.discard_served_instance
        api.base_instance.configuration = api.instance_configuration
        api.instances.flat_map { |instance| mounting_apis(instance) }.uniq.each do |mounting|
          mounting.mark_deferred
          mounting.discard_served_instance
        end
        api.subclasses.each { |subclass| rebuild_configured(subclass) }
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

      # Answers what the base instance does and this API has no copy of (see
      # {.override_all_methods!}): a method this API overrides, when the
      # override calls +super+, and one Grape::API::Instance gained since this
      # API was defined. The call is recorded as a copy records it. Without
      # that, no mount has what it declares.
      def method_missing(name, *args, **kwargs, &block)
        return super unless respond_to_missing?(name, false)
        return base_instance.public_send(name, *args, **kwargs, &block) if NON_OVERRIDABLE.include?(name)

        record_call(name, args, kwargs, block)
      end

      def respond_to_missing?(name, *)
        (!base_instance.nil? && base_instance.respond_to?(name)) || super
      end

      # Records a call as a step of the set up. A read (see SETTING_READERS and
      # KEYED_SETTING_READERS) is answered by the last instance, which is where
      # add_setup takes its answer from, without being recorded.
      def record_call(method, args, kwargs, block)
        step = { method:, args:, kwargs:, block: }
        return replay_step_on(@instances.last, **step) if setting_read?(method, args, kwargs, block)

        add_setup(**step)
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

        eval_args, eval_kwargs = step_arguments(instance.configuration, method, args, kwargs)
        response = instance.__send__(method, *eval_args, **eval_kwargs, &block)

        return defer(response, method:, args:, kwargs:, block:) if skip_immediate_run?(instance, [response], kwargs)

        evaluate_arguments(instance.configuration, response).first
      end

      # The arguments of a step, with what they read from +configuration+.
      def step_arguments(configuration, method, args, kwargs)
        eval_args = evaluate_arguments(configuration, *args)
        eval_kwargs = kwargs.deep_transform_values { |v| evaluate_arguments(configuration, v).first }
        return [eval_args, eval_kwargs] unless MOUNT_STEPS.include?(method)

        eval_args[1] = forwarded(configuration, args[1], eval_args[1]) if args.size > 1
        [eval_args, forwarded(configuration, kwargs, eval_kwargs)]
      end

      # The options of a mount as +evaluated+, with their +with:+ less the keys
      # read from a configuration that does not hold them. Passed as +nil+,
      # they would replace what the mounted API was configured with (see
      # {.configure}). A key the configuration holds is passed, +nil+ included.
      def forwarded(configuration, options, evaluated)
        return evaluated unless options.is_a?(Hash) && options[:with].is_a?(Hash)

        declared = options[:with]
        evaluated.merge(with: evaluated[:with].reject { |key, _value| declared[key].is_a?(Grape::Util::Lazy::Value) && !declared[key].set_in?(configuration) })
      end

      # Keeps a step the base instance left out, or whose block it answered
      # unevaluated, for the APIs that subclass this one (see
      # {.deferred_steps}), and has this API served from another instance (see
      # {.served_instance}).
      def defer(response = nil, **step)
        @deferred_steps << step
        mark_deferred
        # A subclass built before this step must be rebuilt to run it.
        SERVED_LOCK.synchronize { discard_served_subclasses } if subclasses.any? { |subclass| built?(subclass) }
        response
      end

      def discard_served_subclasses(api = self)
        api.subclasses.each do |subclass|
          subclass.discard_served_instance
          discard_served_subclasses(subclass)
        end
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
