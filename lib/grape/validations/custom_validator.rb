# frozen_string_literal: true

module Grape
  module Validations
    # Until 5.0: how ParamsScope#scoped_validator builds a validator of a
    # class Grape does not ship. It may read +@scope+, so it is built for its
    # declaration, with the scope, unless its #initialize takes none. Its
    # #validate or #validate! may take no scope either, and it is then called
    # without one (see Validators::Base#validate).
    #
    # What 5.0 will not do is deprecated when the class is declared: an
    # #initialize that requires the scope, and a #validate or #validate!
    # that takes none. A class that does neither gets a DeprecatedScope,
    # which warns when the validator reads it.
    module CustomValidator
      POSITIONAL = %i[req opt].freeze
      VALIDATE_ARGUMENTS = { validate: 'request', validate!: 'params' }.freeze
      private_constant :POSITIONAL, :VALIDATE_ARGUMENTS

      module_function

      # +declaration+ is what ParamsScope#scoped_validator builds a validator
      # from: its class, attrs, options, required and opts.
      def bind(declaration, scope)
        validator_class = declaration.first
        deprecations = deprecations(validator_class)
        deprecations.each { |message| Grape.deprecator.warn(message) }
        validator = build(declaration, deprecations.empty? ? DeprecatedScope.new(scope, validator_class) : scope)
        return InOwnScope.new(validator, scope) if validates_in_own_scope?(validator_class)

        Scoped.new(validator, scope)
      end

      # The validator +declaration+ makes, given +scope+ if its #initialize
      # takes one.
      def build((validator_class, attrs, options, required, opts), scope)
        return validator_class.new(attrs, options, required, opts) unless takes_scope?(validator_class)

        validator_class.new(attrs, options, required, scope, opts)
      end

      # What +validator_class+ is called with that 5.0 will not call it with.
      def deprecations(validator_class)
        messages = []
        if requires_scope?(validator_class)
          messages << "`#{validator_class}#initialize` taking the scope of its params is deprecated. Grape 5.0 builds validators " \
                      'without one: define `initialize(attrs, options, required, opts)`.'
        end
        VALIDATE_ARGUMENTS.each do |name, argument|
          next unless validator_class.instance_method(name).arity == 1

          messages << "`#{validator_class}##{name}(#{argument})` without a scope argument is deprecated. Grape 5.0 calls " \
                      "`#{name}(#{argument}, scope)` with the scope the validator runs in."
        end
        messages
      end

      # Whether +validator_class+'s #initialize can be given the scope, as
      # every #initialize before 5.0 was.
      def takes_scope?(validator_class)
        parameters = validator_class.instance_method(:initialize).parameters
        parameters.any? { |type, _| type == :rest } || parameters.count { |type, _| POSITIONAL.include?(type) } >= 5
      end

      # Whether +validator_class+'s #initialize cannot be built without the
      # scope.
      def requires_scope?(validator_class)
        validator_class.instance_method(:initialize).parameters.count { |type, _| type == :req } >= 5
      end

      # Whether +validator_class+ overrides #validate or #validate! with a
      # method that takes no scope.
      def validates_in_own_scope?(validator_class)
        VALIDATE_ARGUMENTS.each_key.any? { |name| validator_class.instance_method(name).arity == 1 }
      end

      # What a custom validator built with a scope finds in +@scope+ and
      # #scope until 5.0: that scope, warning the first time the validator
      # uses it.
      class DeprecatedScope < BasicObject
        def initialize(scope, validator_class)
          @scope = scope
          @validator_class = validator_class
          @warned = false
        end

        # A BasicObject has no #respond_to? to ask #respond_to_missing?: it
        # comes here and is forwarded too.
        def method_missing(name, ...) # rubocop:disable Style/MissingRespondToMissing
          deprecated(::Kernel.caller_locations(1)) unless @warned
          @scope.__send__(name, ...)
        end

        private

        def deprecated(callstack)
          @warned = true
          ::Grape.deprecator.warn(
            "`@scope` and `scope` in `#{@validator_class}` are deprecated. Grape 5.0 shares a validator between the scopes " \
            'that declare it alike: take the scope from `validate(request, scope)` or `validate!(params, scope)`, ' \
            'and let `validation_error!` name the param.',
            callstack
          )
        end
      end

      # A custom validator with the scope that declared it. Its #validate may
      # be its own, and raise for an attribute by its name alone, which is
      # named in the scope here (see Validators::Base#validation_error!).
      # #validate! is only called for a +oneof+ variant, which keeps no
      # error.
      class Scoped < ScopedValidator
        def validate(request)
          @validator.validate(request, @scope)
        rescue Validators::Base::AttributeError => e
          raise e.name_in(@scope)
        end

        def validate!(params)
          @validator.validate!(params, @scope)
        end
      end

      # A custom validator whose #validate or #validate! takes no scope,
      # called without one: it runs in the scope it was built with.
      class InOwnScope < ScopedValidator
        def validate(request)
          @validator.validate(request)
        rescue Validators::Base::AttributeError => e
          raise e.name_in(@scope)
        end

        def validate!(params)
          @validator.validate!(params)
        end
      end
    end
  end
end
