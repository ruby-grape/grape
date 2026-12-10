# frozen_string_literal: true

module Grape
  module Validations
    module Validators
      class ExactlyOneOfValidator < MultipleParamsBase
        shared_across_scopes

        def initialize(...)
          super
          @exactly_one_exception_message = message(:exactly_one)
          @mutual_exclusion_exception_message = message(:mutual_exclusion)
        end

        def validate_params!(params)
          present = present_attrs(params)
          return if present.length == 1

          attributes_error!(group, @exactly_one_exception_message) if present.empty?
          attributes_error!(present, @mutual_exclusion_exception_message)
        end
      end
    end
  end
end
