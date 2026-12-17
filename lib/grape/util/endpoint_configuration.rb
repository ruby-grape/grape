# frozen_string_literal: true

module Grape
  module Util
    class EndpointConfiguration < Lazy::ValueHash
      def initialize(config, on_write = nil)
        super(config, [], on_write)
      end
    end
  end
end
