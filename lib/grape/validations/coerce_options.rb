# frozen_string_literal: true

module Grape
  module Validations
    # Immutable value object describing how a parameter is coerced. Assembled
    # by {ValidationsSpec#coerce_options} from the parsed +type+/+coerce_with+/
    # +coerce_message+ declaration — never written by the user — and consumed
    # by {ParamsScope#check_coerce_with} / {ParamsScope#validate_coerce} and by
    # {Validators::CoerceValidator} (which receives it as its
    # +options+ argument).
    #
    # All three fields may be +nil+ (e.g. a remountable API evaluated on its
    # base instance has no resolved +type+ yet).
    # +coerce_method+ (not +method+) avoids shadowing +Object#method+.
    CoerceOptions = Data.define(:type, :coerce_method, :message) do
      def initialize(type: nil, coerce_method: nil, message: nil)
        super
      end
    end

    class CoerceOptions
      # Every CoerceValidator holds one, and most declarations name a type
      # that others name as well: each is built once and shared. Not a
      # callable +coerce_method+, which is a new object each time its
      # declaration runs (Types.build_coercer does not cache it either), nor
      # the coercer of a multiple-type declaration, built for it alone.
      def self.for(type:, coerce_method:, message:)
        return new(type:, coerce_method:, message:) if coerce_method.respond_to?(:call) || type.is_a?(Types::VariantCollectionCoercer)

        Cache[[type, coerce_method, message]]
      end

      class Cache < Grape::Util::Cache
        def initialize
          super
          @cache = Hash.new do |h, (type, coerce_method, message)|
            h[[type, coerce_method, message]] = CoerceOptions.new(type:, coerce_method:, message:)
          end
        end
      end
      private_constant :Cache
    end
  end
end
