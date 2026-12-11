# frozen_string_literal: true

module Grape
  module Validations
    # One of Grape's validators with the scope that declared it: what an
    # endpoint's validations hold (see ParamsScope#scoped_validator). The
    # validator holds no scope, so that one is shared by every declaration
    # that makes it alike.
    class ScopedValidator
      extend Grape::Util::FreezeOnNew

      attr_reader :validator, :scope

      def initialize(validator, scope)
        @validator = validator
        @scope = scope
        @always_validated = scope.always_validated?
      end

      # Validators::Base#validate, run here rather than in a frame of its own:
      # none of Grape's validators overrides it.
      def validate(request)
        params = request.params
        return unless @always_validated || @scope.should_validate?(params)

        @validator.validate!(params, @scope)
      end

      def validate!(params)
        @validator.validate!(params, @scope)
      end

      def fail_fast?
        @validator.fail_fast?
      end
    end
  end
end
