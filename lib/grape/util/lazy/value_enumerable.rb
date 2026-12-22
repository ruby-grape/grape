# frozen_string_literal: true

module Grape
  module Util
    module Lazy
      class ValueEnumerable < Value
        def [](key)
          return Value.new(nil).reached_by(access_keys, key) if @value_hash[key].nil?

          @value_hash[key].reached_by(access_keys, key)
        end

        def fetch(access_keys)
          access_keys.reduce(self) { |node, key| node[key] }
        end

        def []=(key, value)
          if @on_write
            @on_write.call { store(key, value) }
          else
            store(key, value)
          end
        end

        # @return [Boolean] whether a value is held at +access_keys+, +nil+ included.
        def set?(access_keys)
          node = self
          access_keys.all? do |key|
            held = node.is_a?(ValueEnumerable) && node.holds?(key)
            node = node.held(key) if held
            held
          end
        end

        protected

        def holds?(key)
          return @value_hash.key?(key) if @value_hash.is_a?(Hash)

          key.is_a?(Integer) && key.between?(-@value_hash.size, @value_hash.size - 1)
        end

        def held(key)
          @value_hash[key]
        end

        private

        # Writes without reporting it, as building the value does.
        def store(key, value)
          value_class = case value
                        when Hash
                          ValueHash
                        when Array
                          ValueArray
                        else
                          Value
                        end
          @value_hash[key] = value_class.new(value, [], @on_write)
        end
      end
    end
  end
end
