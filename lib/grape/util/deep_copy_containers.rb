# frozen_string_literal: true

module Grape
  module Util
    # Copies every Hash and Array in a value, at any depth, and shares
    # everything else, so that what is written into the copy's Hashes and
    # Arrays -- by validators, into a param -- never reaches the original.
    # The leaves stay shared: +deep_dup+ reaches a Tempfile by delegation and
    # returns the File it wraps, which Types::File then rejects.
    #
    #   default = { tags: [] }.freeze
    #   copy = Grape::Util::DeepCopyContainers.call(default)
    #   copy[:tags] << 'a' # default[:tags] is still []
    module DeepCopyContainers
      extend DeepWalk

      def self.walk_hash(hash) = hash.dup.transform_values! { |element| call(element) }
      private_class_method :walk_hash
    end
  end
end
