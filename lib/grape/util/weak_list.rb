# frozen_string_literal: true

module Grape
  module Util
    # A list that does not keep its elements alive, in the order they were
    # added. Grape::API lists its instances in one: a mount belongs to the API
    # mounting it, and goes when that API does.
    class WeakList
      include Enumerable

      def initialize
        @positions = ObjectSpace::WeakMap.new
        @added = 0
      end

      def <<(element)
        @positions[element] = (@added += 1)
        self
      end

      def delete(element)
        @positions.delete(element)
      end

      def each(&)
        @positions.to_a.sort_by!(&:last).map!(&:first).each(&)
        self
      end

      def size
        @positions.size
      end

      def last
        to_a.last
      end
    end
  end
end
