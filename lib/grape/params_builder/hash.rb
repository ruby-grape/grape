# frozen_string_literal: true

module Grape
  module ParamsBuilder
    class Hash < Base
      def self.call(params)
        Grape::Util::DeepSymbolizeKeys.call(params)
      end
    end
  end
end
