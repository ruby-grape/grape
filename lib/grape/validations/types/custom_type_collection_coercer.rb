# frozen_string_literal: true

module Grape
  module Validations
    module Types
      # See {CustomTypeCoercer} for details on types
      # that will be supported by this coercer.
      # This coercer works in the same way as +CustomTypeCoercer+
      # except that it expects to receive an array of strings to
      # coerce and will return an array (or optionally, a set)
      # of coerced values.
      #
      # +CustomTypeCoercer+ is already capable of providing type
      # checking for arrays where an independent coercion method
      # is supplied. As such, +CustomTypeCollectionCoercer+ does
      # not allow for such a method to be supplied independently
      # of the type.
      class CustomTypeCollectionCoercer < CustomTypeCoercer
        # A new coercer for collections of the given type.
        #
        # @param type [Class,#parse]
        #   type to which items in the array should be coerced.
        #   Must implement a +parse+ method which accepts a string,
        #   and for the purposes of type-checking it may either be
        #   a class, or it may implement a +coerced?+, +parsed?+ or
        #   +call+ method (in that order of precedence) which
        #   accepts a single argument and returns true if the given
        #   array item has been coerced correctly.
        # @param set [Boolean]
        #   when true, a +Set+ will be returned by {#call} instead
        #   of an +Array+ and duplicate items will be discarded.
        def initialize(type, set: false)
          super(type)
          @set = set
        end

        # Coerces the given value.
        #
        # @param value [Object] the candidate collection
        # @return [Array,Set,InvalidValue] the parsed items as an +Array+ or a +Set+,
        #   or an {InvalidValue} for a non-Enumerable, a Hash or an item that fails to parse
        def call(value)
          return InvalidValue.new if !value.is_a?(Enumerable) || value.is_a?(Hash)

          coerced = value.map do |item|
            coerced_item = super(item)

            return coerced_item if coerced_item.is_a?(InvalidValue)

            coerced_item
          end

          @set ? Set.new(coerced) : coerced
        end
      end
    end
  end
end
