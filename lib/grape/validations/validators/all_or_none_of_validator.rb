# frozen_string_literal: true

module Grape
  module Validations
    module Validators
      class AllOrNoneOfValidator < MultipleParamsBase
        shared_across_scopes
        default_message_key :all_or_none

        def validate_params!(params)
          present = present_attrs(params)
          return if present.empty? || present.length == group.length

          attributes_error!(group)
        end
      end
    end
  end
end
