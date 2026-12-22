# frozen_string_literal: true

module Grape
  module Util
    module Lazy
      class Value < Base
        attr_reader :access_keys

        # @param on_write [#call, nil] called with each write to a
        #   ValueEnumerable, at any depth, as a block for it to run: it sees
        #   the configuration before and after the write.
        def initialize(value, access_keys = [], on_write = nil)
          super()
          @value = value
          @access_keys = access_keys
          @on_write = on_write
        end

        def evaluate_from(configuration)
          matching_lazy_value = configuration.fetch(@access_keys)
          matching_lazy_value.evaluate
        end

        def evaluate
          @value
        end

        # @return [Boolean] whether +configuration+ holds what this reads,
        #   whatever the value there, +nil+ included.
        def set_in?(configuration)
          configuration.set?(@access_keys)
        end

        # A read has no value where an API is declared, so it cannot be
        # compared or negated there: it is an object, always truthy and equal
        # to nothing, whatever the configuration turns out to hold. Answering
        # would quietly decide <tt>given(configuration[:secure] == true)</tt>
        # and <tt>given(!configuration[:public])</tt> against the declaration,
        # so these raise instead.
        #
        # @raise [Grape::Exceptions::UnevaluatedConfiguration]
        def ==(_other)
          raise Grape::Exceptions::UnevaluatedConfiguration.new(@access_keys, '==')
        end

        # (see #==)
        def !=(_other)
          raise Grape::Exceptions::UnevaluatedConfiguration.new(@access_keys, '!=')
        end

        # (see #==)
        def !
          raise Grape::Exceptions::UnevaluatedConfiguration.new(@access_keys, '!')
        end

        def reached_by(parent_access_keys, access_key)
          @access_keys = parent_access_keys + [access_key]
          self
        end
      end
    end
  end
end
