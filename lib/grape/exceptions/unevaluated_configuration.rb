# frozen_string_literal: true

module Grape
  module Exceptions
    # Raised when a +configuration+ value is compared or negated where an API
    # is declared, before there is a configuration to read it from (see
    # Grape::Util::Lazy::Value).
    class UnevaluatedConfiguration < Base
      def initialize(path, operator)
        super(message: compose_message(:unevaluated_configuration, read: "configuration#{path.map { |key| "[#{key.inspect}]" }.join}", operator:))
      end
    end
  end
end
