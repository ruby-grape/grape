# frozen_string_literal: true

module Grape
  module Validations
    module Validators
      class MutuallyExclusiveValidator < MultipleParamsBase
        shared_across_scopes
        default_message_key :mutual_exclusion

        def validate_params!(params)
          present = present_attrs(params)
          return if present.length <= 1

          attributes_error!(present)
        end
      end
    end
  end
end
