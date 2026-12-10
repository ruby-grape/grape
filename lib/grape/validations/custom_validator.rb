# frozen_string_literal: true

module Grape
  module Validations
    # Until 5.0: how ParamsScope#scoped_validator builds a validator of a
    # class Grape does not ship. It may read +@scope+, so it is built for its
    # declaration, with the scope, unless its #initialize takes none. Its
    # #validate or #validate! may take no scope either, and it is then called
    # without one (see Validators::Base#validate).
    module CustomValidator
      POSITIONAL = %i[req opt].freeze
      private_constant :POSITIONAL

      module_function

      # +declaration+ is what ParamsScope#scoped_validator builds a validator
      # from: its class, attrs, options, required and opts.
      def bind((validator_class, attrs, options, required, opts), scope)
        validator =
          if takes_scope?(validator_class)
            validator_class.new(attrs, options, required, scope, opts)
          else
            validator_class.new(attrs, options, required, opts)
          end
        return InOwnScope.new(validator, scope) if validates_in_own_scope?(validator_class)

        Scoped.new(validator, scope)
      end

      # Whether +validator_class+'s #initialize can be given the scope, as
      # every #initialize before 5.0 was.
      def takes_scope?(validator_class)
        parameters = validator_class.instance_method(:initialize).parameters
        parameters.any? { |type, _| type == :rest } || parameters.count { |type, _| POSITIONAL.include?(type) } >= 5
      end

      # Whether +validator_class+ overrides #validate or #validate! with a
      # method that takes no scope.
      def validates_in_own_scope?(validator_class)
        %i[validate validate!].any? { |name| validator_class.instance_method(name).arity == 1 }
      end

      # A custom validator with the scope that declared it. Its #validate may
      # be its own, and raise for an attribute by its name alone, which is
      # named in the scope here (see Validators::Base#validation_error!).
      class Scoped < ScopedValidator
        def validate(request)
          @validator.validate(request, @scope)
        rescue Validators::Base::AttributeError => e
          raise e.name_in(@scope)
        end

        def validate!(params)
          @validator.validate!(params, @scope)
        rescue Validators::Base::AttributeError => e
          raise e.name_in(@scope)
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
        rescue Validators::Base::AttributeError => e
          raise e.name_in(@scope)
        end
      end
    end
  end
end
