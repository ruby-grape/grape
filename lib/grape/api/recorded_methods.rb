# frozen_string_literal: true

module Grape
  class API
    # The DSL of Grape::API::Instance as an API answers it: each call is
    # recorded, to be replayed on every mount (see API.record_call). Each is
    # defined once and shared by all APIs (see API.override_all_methods!).
    module RecordedMethods
      class << self
        # The recorded method +name+, defined when the first API asks for it.
        def [](name)
          define_method(name) { |*args, **kwargs, &block| record_call(name, args, kwargs, block) } unless method_defined?(name, false)
          instance_method(name)
        end

        # Whether +method+ is one of these, given to an API as its own.
        def recorded?(method)
          method.source_location&.first == __FILE__
        end
      end
    end
  end
end
