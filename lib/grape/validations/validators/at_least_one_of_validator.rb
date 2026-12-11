# frozen_string_literal: true

module Grape
  module Validations
    module Validators
      class AtLeastOneOfValidator < MultipleParamsBase
        shared_across_scopes
        default_message_key :at_least_one

        def validate_params!(params)
          return unless present_attrs(params).empty?

          attributes_error!(group)
        end
      end
    end
  end
end
