# frozen_string_literal: true

module Grape
  module Validations
    module Validators
      class AllowBlankValidator < Base
        shared_across_scopes
        default_message_key :blank

        def initialize(...)
          super
          @value = option_value
        end

        def validate_param!(attr_name, params)
          return if @value

          return unless blank_or_holds_blank?(params[attr_name])

          validation_error!(attr_name)
        end

        private

        # +false+ is a value: AS's +blank?+ says otherwise. A collection that
        # holds a blank element is no more a value than an empty one. A Hash
        # in a collection is passed over, even an empty one: its members are
        # params of their own, and an Array of them can be long.
        def blank_or_holds_blank?(value)
          return false if value == false
          return true if Grape::Util::Scrub.blank?(value)

          (value.is_a?(Array) || value.is_a?(Set)) && value.any? { |element| !element.is_a?(Hash) && blank_or_holds_blank?(element) }
        end
      end
    end
  end
end
