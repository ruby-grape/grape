# frozen_string_literal: true

module Grape
  module Validations
    module Validators
      # Base class for all parameter validators.
      #
      # == Freeze contract
      # Validator instances are shared across requests and are frozen after
      # initialization (via +.new+). #initialize freezes +attrs+ and
      # deep-freezes +options+, so subclass ivars derived from them are frozen
      # by construction. Lazy ivar assignment (e.g. +memoize+, <tt>||=</tt>)
      # will raise +FrozenError+ at request time.
      #
      # == Scope
      # A validator holds no scope: the endpoint runs it through a
      # {Grape::Validations::ScopedValidator}, which hands it the scope that
      # declared it, so that Grape shares one instance of its own validators
      # between the declarations that make them alike (see
      # ParamsScope#validate). Until 5.0, a custom validator is still built
      # for its declaration, with the scope in +@scope+, which is deprecated
      # (see CustomValidator).
      class Base
        extend Forwardable
        extend Grape::Util::FreezeOnNew
        include Grape::Util::Translation

        # Match only errors that validation can turn into an invalid value.
        # A Halt already carries the response the endpoint chose.
        module NonHaltError
          def self.===(exception)
            exception.is_a?(StandardError) && !exception.is_a?(Grape::Exceptions::Halt)
          end
        end
        private_constant :NonHaltError

        attr_reader :attrs

        # +allow_blank+ / +fail_fast+ are read straight off the internal
        # {Grape::Validations::SharedOptions} value object; no per-validator
        # ivars. The object is built from the +opts+ Hash in #initialize, so
        # the public 5th-argument contract stays a plain Hash.
        def_delegators :@opts, :allow_blank, :fail_fast

        alias fail_fast? fail_fast
        alias allow_blank? allow_blank

        class << self
          # Declares the default I18n message key used by +validation_error!+.
          # Subclasses that only need a single fixed error message can declare it
          # at the class level instead of overriding +initialize+:
          #
          #   class MyValidator < Grape::Validations::Validators::Base
          #     default_message_key :my_error
          #   end
          #
          # The key is resolved through +message+, so a per-option +:message+
          # override still takes precedence.
          def default_message_key(key = nil)
            if key
              @default_message_key = key
            else
              @default_message_key || (superclass.respond_to?(:default_message_key) ? superclass.default_message_key : nil)
            end
          end

          def inherited(klass)
            super
            Validations.register(klass)
          end

          # Whether ParamsScope#validate builds this class without a scope and
          # shares an instance between the declarations that make the same
          # one. Grape's own validators say so for themselves, and a subclass
          # does not inherit it: until 5.0, it may read +@scope+.
          def shared_across_scopes?
            @shared_across_scopes == true
          end

          private

          def shared_across_scopes
            @shared_across_scopes = true
          end
        end

        # What #validation_error! raises for attributes by their names in the
        # scope the validator runs in, which it does not know: whoever runs it
        # there names them (see #name_in).
        class AttributeError < Grape::Exceptions::Validation
          # +index+ is that of an element of the one param.
          def initialize(names, message, index: nil)
            super(params: names, message:)
            @index = index
          end

          # Turns the attributes' names into the params' full names in
          # +scope+, in place, and returns the error.
          def name_in(scope)
            @params = @params.dup if @params.frozen?
            @params.map! { |name| scope.full_name(name) }
            @params[0] = "#{@params[0]}[#{@index}]" if @index
            self
          end
        end

        # Creates a new Validator from options specified
        # by a +requires+ or +optional+ directive during
        # parameter definition.
        # @param attrs [Array] names of attributes to which the Validator applies
        # @param options [Object] implementation-dependent Validator options; deep-frozen on assignment
        # @param required [Boolean] attribute(s) are required or optional
        # @param scope [ParamsScope, nil] the scope that declared a custom
        #   validator, until 5.0; Grape's own validators get none
        # @param opts [Hash] shared validator options; only +:allow_blank+ and
        #   +:fail_fast+ are consulted (other keys ignored, as before)
        # The optional +scope+ before +opts+ takes both the four arguments of
        # 5.0 and the five a custom validator's +super+ passes until then.
        def initialize(attrs, options, required, scope = nil, opts) # rubocop:disable Style/OptionalArguments
          @attrs = Array(attrs).freeze
          @options = Grape::Util::DeepFreeze.deep_freeze(options)
          @required = required
          @scope = scope
          @opts = SharedOptions.for(allow_blank: opts[:allow_blank], fail_fast: opts.fetch(:fail_fast, false))
          @exception_message = message(self.class.default_message_key) if self.class.default_message_key
          @validates_missing = validates_missing?
        end

        # Validates a given request.
        # @note Override #validate! unless you need to access the entire request.
        # @param request [Grape::Request] the request currently being handled
        # @param scope [ParamsScope] the scope the validator runs in. Until
        #   5.0, a custom validator whose #validate or #validate! takes no
        #   scope is called without one, and runs in its own.
        # @raise [Grape::Exceptions::Validation] if validation failed
        # @return [void]
        def validate(request, scope = nil)
          return validate_in_own_scope(request) unless scope

          params = request.params
          return unless scope.always_validated? || scope.should_validate?(params)

          validate!(params, scope)
        end

        # Validates a given parameter hash.
        # @note Override #validate_param! for per-parameter validation,
        #   or #validate if you need access to the entire request.
        # @param params [Hash] parameters to validate
        # @param scope [ParamsScope] the scope the validator runs in; until
        #   5.0, its own when not given (see #validate)
        # @raise [Grape::Exceptions::Validation] if validation failed
        # @return [void]
        def validate!(params, scope = @scope)
          return validate_elements!(scope.params(params), scope) if scope.direct_elements?

          scoped = scope.params(params) if scope.direct_params?
          return validate_attributes!(scoped, scope) if scoped.is_a?(Hash)

          validate_iterated!(params, scope)
        end

        protected

        # Validates a single attribute. Override in subclasses.
        # @param attr_name [Symbol, String] the attribute name
        # @param params [Hash] the parameter hash containing the attribute
        # @raise [Grape::Exceptions::Validation] if validation failed
        # @return [void]
        def validate_param!(attr_name, params)
          raise NotImplementedError
        end

        private

        attr_reader :options, :scope, :required, :exception_message

        alias required? required

        # Whether #validate_param! is asked about an attribute the params do
        # not hold, or params that are not a Hash. PresenceValidator is, to
        # report it missing, and CoerceValidator of a required one, which
        # tells for itself.
        # Every other validator sees only the params a request sent, whether
        # they are required or not, so a missing one is reported once, and a
        # custom validator is never handed one that is not there. The other
        # built-in validators count on it: they read the attribute without
        # asking first whether the params are a Hash that holds it.
        def validates_missing?
          false
        end

        # Until 5.0: #validate called without a scope, for a custom validator
        # built with its own (see ParamsScope#validate). #validate! is called
        # without one too, as the validator may override it so.
        def validate_in_own_scope(request)
          params = request.params
          return unless @scope.always_validated? || @scope.should_validate?(params)

          validate!(params)
        end

        # #validate! on a scope with no Array scope and no +given+ on its
        # chain, once its params resolved to a Hash: the root scope and the
        # Hash scopes under it, required or optional, which is most validators
        # of most endpoints. There the iterator hands back that Hash alone,
        # and no scope on the chain has a dependency to meet. An optional one
        # is only passed over when its params are empty, and #validate does
        # not get this far with those (see ParamsScope#should_validate?). So
        # the checks around the attribute loop drop out. The machinery cost
        # more than the validation itself.
        def validate_attributes!(params, scope)
          array_errors = nil

          @attrs.each do |attr_name|
            validate_param!(attr_name, params) if @validates_missing || params.key?(attr_name)
          rescue Grape::Exceptions::Validation => e
            (array_errors ||= []) << named_in(scope, e)
          end

          raise Grape::Exceptions::ValidationArrayErrors.new(array_errors) if array_errors
        end

        # #validate_attributes! for each element of an Array scope, such as
        # +requires :items, type: Array do+ at the root, when it is the only
        # scope on the chain that iterates elements: its params are then the
        # request's Array as it came in, with no nesting for the iterator to
        # descend into. It depends on no other param and every scope above it
        # is always validated, so the iterator's per-element checks come down
        # to the index it records for the error names and passing over the
        # placeholder of an optional scope that was left out. An optional
        # scope whose elements are all empty is passed over too, as the
        # iterator does; otherwise an empty element was sent, and is validated
        # like any other. An element that is not a Hash goes through the same
        # +hash_like?+ test as on the iterator path, and the members of a scope
        # that did not get an Array are left alone, as they are there: the
        # scope's own type check reports it.
        def validate_elements!(elements, scope)
          return unless elements.is_a?(Array)
          return if passed_over_elements?(elements, scope)

          indices = ParamScopeTracker.current_index_tracker
          array_errors = nil

          elements.each_with_index do |element, index|
            indices&.store(scope, index)
            next if ParamsScope::EmptyOptionalValue.equal?(element)

            array_errors = validate_element_attributes(element, array_errors, scope)
          end

          raise Grape::Exceptions::ValidationArrayErrors.new(array_errors) if array_errors
        end

        # #validate! on every other scope: each value the iterator yields is
        # validated, unless the scope passes it over or depends on a param it
        # does not meet.
        def validate_iterated!(params, scope)
          # we collect errors inside array because
          # there may be more than one error per field
          array_errors = nil

          scope.attributes_iterator.each(params) do |val, element|
            next if passed_over?(val, element, scope)
            next unless scope.meets_dependency?(val, params)

            array_errors = validate_element_attributes(val, array_errors, scope)
          end

          raise Grape::Exceptions::ValidationArrayErrors.new(array_errors) if array_errors
        end

        # Runs #validate_param! for each attribute +element+ holds, or for every
        # one when this validator reports a missing one (see
        # #validates_missing?), and returns +array_errors+ with what failed
        # appended, named in +scope+, allocating it on the first failure.
        def validate_element_attributes(element, array_errors, scope)
          @attrs.each do |attr_name|
            validate_param!(attr_name, element) if @validates_missing || (hash_like?(element) && element.key?(attr_name))
          rescue Grape::Exceptions::Validation => e
            (array_errors ||= []) << named_in(scope, e)
          end
          array_errors
        end

        # Whether #validate! leaves +val+ alone: in an optional scope, an empty
        # value that is not an element the request sent (see AttributesIterator).
        def passed_over?(val, element, scope)
          !scope.required? && !element && empty_element?(val)
        end

        # Whether #validate_elements! leaves +elements+ alone: an optional
        # scope's Array whose elements are all empty, as the iterator does.
        def passed_over_elements?(elements, scope)
          !scope.required? && elements.all? { |element| empty_element?(element) }
        end

        # What an optional scope passes over: its params given empty in an
        # element of an Array further up, or the placeholder +map_params+ puts
        # where they were not given at all. The iterator drops that placeholder
        # itself; #validate_elements! meets it when a scope above was handed an
        # Array instead of a Hash. An empty element of the scope's own Array is
        # passed over only when every element of that Array is empty.
        def empty_element?(element)
          return true if ParamsScope::EmptyOptionalValue.equal?(element)

          element.respond_to?(:empty?) ? element.empty? : element.nil?
        end

        # Raises for +attr_name_or_params+: an attribute's name, which the
        # scope the validator runs in turns into the param's full name, or
        # full names already.
        def validation_error!(attr_name_or_params, message = exception_message)
          raise Grape::Exceptions::Validation.new(params: attr_name_or_params, message:) if attr_name_or_params.is_a?(Array)

          raise AttributeError.new([attr_name_or_params], message)
        end

        # #validation_error! for several attributes at once, by their names.
        def attributes_error!(names, message = exception_message)
          raise AttributeError.new(names, message)
        end

        # +error+ as the request gets it: an AttributeError's attributes named
        # in +scope+.
        def named_in(scope, error)
          error.is_a?(AttributeError) ? error.name_in(scope) : error
        end

        def hash_like?(obj)
          obj.respond_to?(:key?)
        end

        def options_key?(key, given_options = nil)
          current_options = given_options || options
          hash_like?(current_options) && current_options.key?(key) && !current_options[key].nil?
        end

        # Returns the effective message for a validation error.
        # Prefers an explicit +:message+ option, then +default_key+.
        # If both are nil, the block (if given) is called to compute a fallback —
        # useful for validators that build a message Hash for deferred i18n interpolation.
        # @example
        #   @exception_message = message(:presence)             # symbol key or custom message
        #   @exception_message = message { build_hash_message } # computed fallback
        def message(default_key = nil)
          key = options_key?(:message) ? options[:message] : default_key
          return key unless key.nil?

          yield if block_given?
        end

        def option_value
          options_key?(:value) ? options[:value] : options
        end

        # Listed among the helpers a custom validator can call (see README).
        def scrub(value)
          Grape::Util::Scrub.scrub(value)
        end
      end
    end
  end
end
