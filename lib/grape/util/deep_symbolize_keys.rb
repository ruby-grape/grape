# frozen_string_literal: true

module Grape
  module Util
    # Returns a copy of a value in which every Hash, at any depth and inside
    # Arrays too, is a plain Hash with its String keys turned into Symbols.
    # Other keys, and everything that is neither a Hash nor an Array, are
    # kept as they are.
    #
    #   Grape::Util::DeepSymbolizeKeys.call('a' => [{ 'b' => 1 }], 2 => 'c')
    #   # => { a: [{ b: 1 }], 2 => 'c' }
    #
    # ActiveSupport's +deep_symbolize_keys+ answers the same, but slower: it
    # builds each Hash with +Class#new+ and converts each key in a block it
    # yields to, 1.3x the time of this walk on a JSON body of 20 objects.
    # Up to Active Support 8.1, its +each_with_object+ block also took each
    # pair as one packed +[key, value]+ Array: 84 more Arrays and 1.6x the
    # time on that body, until rails/rails#59450 removed them for 8.2.
    module DeepSymbolizeKeys
      extend DeepWalk

      def self.walk_hash(hash)
        symbolized = {}
        hash.each_pair { |key, element| symbolized[key.is_a?(String) ? key.to_sym : key] = call(element) }
        symbolized
      end
      private_class_method :walk_hash
    end
  end
end
