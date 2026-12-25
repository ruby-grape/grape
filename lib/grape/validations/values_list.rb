# frozen_string_literal: true

module Grape
  module Validations
    # What +values+ and +except_values+ list: an Array, a Range, or any other
    # object with an +include?+.
    module ValuesList
      # Whether +values+ holds +value+. A Range with no beginning or no end is
      # asked with +cover?+: its +include?+ raises TypeError unless its bounds
      # are numbers or Times, as with <tt>'m'..</tt> or <tt>Date.today..</tt>.
      # Where +include?+ does answer for such a Range, +cover?+ answers the
      # same. A Range with both bounds keeps its +include?+, which differs for
      # Strings: <tt>('a'..'f')</tt> covers <tt>'bb'</tt> but doesn't include it.
      def self.holds?(values, value)
        return values.cover?(value) if values.is_a?(Range) && (values.begin.nil? || values.end.nil?)

        values.include?(value)
      end
    end
  end
end
