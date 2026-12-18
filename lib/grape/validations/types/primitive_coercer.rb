# frozen_string_literal: true

module Grape
  module Validations
    module Types
      # Coerces the given value to a type defined via a +type+ argument during
      # initialization. When +strict+ is true, it doesn't coerce a value but check
      # that it has the proper type.
      class PrimitiveCoercer < DryTypeCoercer
        # The input classes Virtus refused for a given declared type, keyed by
        # that type. Resolved once in #initialize rather than re-derived from
        # +type+ on every value: the answer only ever depends on the
        # declaration, and every coerced attribute of every request asks.
        REJECTED_INPUTS = { String => [Array, Hash].freeze, Hash => [String].freeze }.freeze

        # What a Boolean param already holds when it needs no coercion.
        # Grape::API::Boolean has no instances for the +instance_of?+ check in
        # #call to find, so a JSON body's +true+ went through dry-types to come
        # back as itself.
        BOOLEAN_VALUES = [true, false].freeze

        def initialize(type, strict: false)
          super

          @coercer = cache_coercer[type]
          @rejected_inputs = REJECTED_INPUTS[type]
          @treat_empty_as_nil = type != String
          @integer = type == Integer
          @boolean = type == Grape::API::Boolean
          @time = type == Time
        end

        def call(val)
          # A value already of the declared type is what the dry-types coercer
          # hands back for it -- the very same object, in both the params and
          # the strict cache -- so the round trip through it only costs time.
          # +instance_of?+ rather than +is_a?+: a subclass is not covered by
          # that, and Coercible::String does rebuild one.
          return val if val.instance_of?(@type)
          return val if @boolean && BOOLEAN_VALUES.include?(val)
          return InvalidValue.new if reject?(val)
          return if val.nil? || treat_as_nil?(val)

          super
        end

        protected

        attr_reader :type

        # This method maintains logic which was defined by Virtus. For example,
        # dry-types is ok to convert an array or a hash to a string, it is supported,
        # but Virtus wouldn't accept it. So, this method only exists to not introduce
        # breaking changes.
        def reject?(val)
          return fractional?(val) if @integer
          return nonexistent_date?(val) if @time
          return false unless @rejected_inputs

          @rejected_inputs.any? { |klass| val.is_a?(klass) }
        end

        # dry-types turns a number into an Integer with Kernel#Integer, which
        # truncates, so a JSON body's 2.99 became 2 while the same value in a
        # query string, "2.99", was rejected. A number with a fractional part
        # is refused instead; a whole one such as 1.0 still becomes 1. Complex
        # numbers have no fractional part to test and are left to dry-types.
        def fractional?(val)
          val.is_a?(Numeric) && val.real? && !(val % 1).zero?
        end

        # Time.parse (and so dry-types) rolls a day that the month does not
        # have over into the next month: '2026-02-30' becomes March 2, while
        # Date and DateTime reject it. Refuse such a date instead, reading the
        # calendar fields the way Time.parse does. A date given without a year
        # is checked against the current year, which Time.parse fills in.
        def nonexistent_date?(val)
          return false unless val.respond_to?(:to_str)

          date = Date._parse(val.to_str)
          mon = date[:mon]
          mday = date[:mday]
          return false unless mon && mday

          !Date.valid_date?(date[:year] || Date.today.year, mon, mday)
        rescue ArgumentError
          false
        end

        # Dry-Types treats an empty string as invalid. However, Grape considers an empty string as
        # absence of a value and coerces it into nil. See a discussion there
        # https://github.com/ruby-grape/grape/pull/2045
        def treat_as_nil?(val)
          @treat_empty_as_nil && val == ''
        end
      end
    end
  end
end
