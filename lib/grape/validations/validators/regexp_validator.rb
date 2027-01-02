# frozen_string_literal: true

module Grape
  module Validations
    module Validators
      class RegexpValidator < Base
        shared_across_scopes
        default_message_key :regexp

        def initialize(...)
          super
          @value = option_value
        end

        def validate_param!(attr_name, params)
          return if elements_of(params[attr_name]).all? { |param| param.nil? || scrub(param.to_s).match?(@value) }

          validation_error!(attr_name)
        end
      end
    end
  end
end
