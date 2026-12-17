# frozen_string_literal: true

module Grape
  module Util
    module Lazy
      class ValueArray < ValueEnumerable
        def initialize(array, access_keys = [], on_write = nil)
          super
          @value_hash = []
          array.each_with_index do |value, index|
            store(index, value)
          end
        end

        def evaluate
          @value_hash.map(&:evaluate)
        end
      end
    end
  end
end
