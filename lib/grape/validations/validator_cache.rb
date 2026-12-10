# frozen_string_literal: true

module Grape
  module Validations
    # Grape's own validators, one for each declaration that makes them
    # alike (see ParamsScope#scoped_validator). Keyed on everything a
    # validator is built from, so a hit is the validator the declaration
    # would have built.
    class ValidatorCache < Grape::Util::Cache
      def initialize
        super
        @cache = Hash.new do |h, declaration|
          validator_class, attrs, options, required, opts = declaration
          h[declaration] = validator_class.new(attrs, options, required, opts)
        end
      end
    end
  end
end
