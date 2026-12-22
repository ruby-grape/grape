# frozen_string_literal: true

module Grape
  module Util
    module Lazy
      class ValueHash < ValueEnumerable
        def initialize(hash, access_keys = [], on_write = nil)
          super
          @value_hash = ActiveSupport::HashWithIndifferentAccess.new
          hash.each do |key, value|
            store(key, value)
          end
        end

        # Holds +hash+ again, and nothing else.
        def replace(hash)
          @value_hash.clear
          hash.each { |key, value| store(key, value) }
        end

        def evaluate
          @value_hash.transform_values(&:evaluate)
        end
      end
    end
  end
end
