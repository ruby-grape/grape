# frozen_string_literal: true

module Grape
  module Util
    # The walk a module that extends it answers with +call+: every Array in
    # a value, at any depth, rebuilt from its walked elements, every Hash
    # handed to the module's private +walk_hash+, and anything else kept as
    # it is. +walk_hash+ builds what the Hash becomes, calling +call+ on
    # each value it keeps.
    #
    #   module Grape::Util::DeepCopyContainers
    #     extend Grape::Util::DeepWalk
    #
    #     def self.walk_hash(hash) = hash.dup.transform_values! { |element| call(element) }
    #     private_class_method :walk_hash
    #   end
    #
    # A hook per Hash rather than a block per key: yielding each key to a
    # block made a walk of a 20-object JSON body 1.35x slower.
    module DeepWalk
      def call(value)
        return value.map { |element| call(element) } if value.is_a?(Array)
        return value unless value.is_a?(Hash)

        walk_hash(value)
      end
    end
  end
end
