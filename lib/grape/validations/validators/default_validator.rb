# frozen_string_literal: true

module Grape
  module Validations
    module Validators
      class DefaultValidator < Base
        shared_across_scopes

        # What answers a missing param's default. Frozen objects rather than
        # procs: a proc carries the validator as its self and the values it
        # closes over as they are, so a compiled API holding one could not be
        # frozen all the way down.
        Value = Data.define(:value) do
          def call(_params) = value
        end

        Copy = Data.define(:value) do
          def call(_params) = value.dup
        end

        # A Hash or Array default is frozen all the way down with the
        # validator's options, so +dup+ alone hands out its nested Hashes and
        # Arrays still frozen. HashWithIndifferentAccess copies them again when
        # the default is written into it, while +build_with :hash+ stores them
        # as they are.
        DeepCopy = Data.define(:value) do
          def call(_params) = Grape::Util::DeepCopyContainers.call(value)
        end

        Deferred = Data.define(:callable) do
          def call(_params) = callable.call
        end
        private_constant :Value, :Copy, :DeepCopy, :Deferred

        def initialize(...)
          super
          # !important, lazy call at runtime
          @default_call = build_default_call(options)
        end

        def validate!(params, scope = @scope)
          scoped = scope.params(params) if scope.direct_params?
          return apply_defaults(scoped) if scoped.is_a?(Hash)

          scope.attributes_iterator.each(params) do |resource_params|
            next unless scope.meets_dependency?(resource_params, params)

            apply_defaults(resource_params) if hash_like?(resource_params)
          end
        end

        private

        def build_default_call(default)
          return Deferred.new(default) if default.is_a?(Proc) && default.arity.zero?
          return default if default.is_a?(Proc)
          return DeepCopy.new(default) if default.is_a?(Hash) || default.is_a?(Array)
          return Copy.new(default) if default.duplicable?

          Value.new(default)
        end

        # Also #validate!'s whole job where Base#validate_attributes! applies:
        # a scope with no Array scope and no +given+ on its chain, once its
        # params resolved to a Hash -- the root scope of every +params+ block
        # with a default in it, and the Hash scopes under it. A scope like
        # that depends on no other param, so the iterator and its dependency
        # check have nothing to add.
        def apply_defaults(params)
          @attrs.each do |attr_name|
            params[attr_name] = @default_call.call(params) if params[attr_name].nil?
          end
        end
      end
    end
  end
end
