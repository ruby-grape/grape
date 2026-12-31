# frozen_string_literal: true

module Grape
  module ParamsBuilder
    class HashieMash < Base
      # Since Hashie 6, a Mash turns only plain Hashes into nested Mashes and
      # keeps a Hash subclass as it is. Rack parses nested query and form
      # params into Rack::QueryParser::Params, a Hash subclass, so they are
      # rebuilt as plain Hashes first. The Mash turns the Symbol keys back
      # into Strings.
      def self.call(params)
        ::Hashie::Mash.new(Grape::Util::DeepSymbolizeKeys.call(params))
      end
    end
  end
end
