# frozen_string_literal: true

module Grape
  module Validations
    module Types
      # This class is intended for use with Grape endpoint parameters that
      # have been declared to be of variant-type using the +:types+ option.
      # +MultipleTypeCoercer+ will build a coercer for each type declared
      # in the array passed to +:types+ using {Types.build_coercer}. It will
      # apply these coercers to parameter values in the order given to
      # +:types+, and will return the value returned by the first coercer
      # to successfully coerce the parameter value. Therefore if +String+ is
      # an allowed type it should be declared last, since it will always
      # successfully "coerce" the value. A type whose coercion raises is
      # skipped, as one that returns an {InvalidValue} is.
      class MultipleTypeCoercer
        extend Grape::Util::FreezeOnNew

        # Construct a new coercer that will attempt to coerce
        # values to the given list of types in the given order.
        #
        # @param types [Array<Class>] list of allowed types
        # @param method [#call,#parse] method by which values should be
        #   coerced. See class docs for default behaviour.
        def initialize(types, method = nil)
          @method = method.respond_to?(:parse) ? method.method(:parse) : method

          @type_coercers = types.map do |type|
            if Types.multiple? type
              VariantCollectionCoercer.new type, @method
            else
              Types.build_coercer type, strict: !@method.nil?
            end
          end.freeze
        end

        # Coerces the given value.
        #
        # @param val [Object] value to be coerced
        # @return [Object,InvalidValue] the coerced result, or an instance
        #   of {InvalidValue} if the value could not be coerced. It carries
        #   the message of the last type that rejected the value with one.
        def call(val)
          # once the value is coerced by the custom method, its type should be checked
          candidate = @method ? @method.call(val) : val
          invalid = nil

          @type_coercers.each do |coercer|
            coerced_val = coercer.call(candidate)
            return coerced_val unless coerced_val.is_a?(InvalidValue)

            invalid = coerced_val if coerced_val.message
          rescue StandardError
            # A custom type's parse may raise on a value meant for another
            # type, as URI.parse does on an Array.
            next
          end

          invalid || InvalidValue.new
        end
      end
    end
  end
end
