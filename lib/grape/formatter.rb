# frozen_string_literal: true

module Grape
  module Formatter
    extend Grape::Util::Registry

    module_function

    # Answers the body as it is, for a format nothing is registered for,
    # +:binary+ among them. A module like the formatters registered here,
    # rather than a lambda: a lambda carries the self it was written under, so
    # it cannot be frozen all the way down.
    #
    # Rack takes only Strings, so any other body is one the format cannot
    # render, and raises as a registered formatter does: Middleware::Formatter
    # answers in the default format when the client chose the format, and
    # with a 500 otherwise, rather than hand the server a chunk it cannot
    # write.
    DEFAULT_LAMBDA_FORMATTER = Module.new do
      def self.call(obj, env)
        return obj if obj.is_a?(String)

        raise Grape::Exceptions::InvalidFormatter.new(obj.class, env[Grape::Env::API_FORMAT])
      end
    end

    def formatter_for(api_format, formatters)
      return formatters[api_format] if formatters&.key?(api_format)

      registry[api_format] || DEFAULT_LAMBDA_FORMATTER
    end
  end
end
