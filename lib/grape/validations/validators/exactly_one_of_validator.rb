# frozen_string_literal: true

module Grape
  module Validations
    module Validators
      class ExactlyOneOfValidator < MultipleParamsBase
        shared_across_scopes

        def initialize(...)
          super
          @exactly_one_exception_message = rule_message(:exactly_one)
          @mutual_exclusion_exception_message = rule_message(:mutual_exclusion)
        end

        def validate_params!(params)
          present = present_attrs(params)
          return if present.length == 1

          attributes_error!(group, @exactly_one_exception_message) if present.empty?
          attributes_error!(present, @mutual_exclusion_exception_message)
        end

        private

        # A Hash given as +message:+ holds one message per rule, unless it has
        # a +:key+: it is then a translation and what to interpolate in it.
        def rule_message(rule)
          custom = message(rule)
          return custom if !custom.is_a?(Hash) || custom.key?(:key)

          custom[rule] || rule
        end
      end
    end
  end
end
