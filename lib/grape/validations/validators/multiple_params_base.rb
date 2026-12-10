# frozen_string_literal: true

module Grape
  module Validations
    module Validators
      class MultipleParamsBase < Base
        def initialize(...)
          super
          @group = @attrs.uniq.freeze
        end

        # Group rules check their attributes together, so they cannot take
        # Base's per-attribute fast paths (see ParamsScope#direct_params? and
        # #direct_elements?).
        def validate!(params, scope = @scope)
          validate_iterated!(params, scope)
        end

        private

        attr_reader :group

        def validate_element_attributes(element, array_errors, scope)
          begin
            validate_params!(element)
          rescue Grape::Exceptions::Validation => e
            (array_errors ||= []) << named_in(scope, e)
          end
          array_errors
        end

        def present_attrs(params)
          return [] unless hash_like?(params)

          group.select { |name| params.key?(name) }
        end
      end
    end
  end
end
