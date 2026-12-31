# frozen_string_literal: true

module Grape
  module Validations
    module Validators
      class ExactlyOneOfValidator < MultipleParamsBase
        shared_across_scopes

        def initialize(...)
          super
          @choices = options[:choices] if options_key?(:choices)
          @exactly_one_exception_message = rule_message(:exactly_one)
          @mutual_exclusion_exception_message = rule_message(:mutual_exclusion)
          @all_or_none_exception_message = rule_message(:all_or_none) if @choices
        end

        def validate_params!(params)
          present = present_attrs(params)
          return if @choices ? @choices.include?(present) : present.length == 1

          attributes_error!(group, @exactly_one_exception_message) if present.empty?

          incomplete = incomplete_choice(present)
          attributes_error!(incomplete, @all_or_none_exception_message) if incomplete
          attributes_error!(present, @mutual_exclusion_exception_message)
        end

        private

        def incomplete_choice(present)
          return unless @choices

          # Only name missing fields if there is a single way to complete the choice.
          candidates = @choices.select { |choice| (present - choice).empty? }
          candidates.length > 1 ? present : candidates.first
        end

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
