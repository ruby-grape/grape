# frozen_string_literal: true

module Grape
  module Validations
    # Holds per-request mutable state that must not live on shared ParamsScope
    # instances. Both trackers are identity-keyed hashes so that ParamsScope
    # objects can serve as keys without relying on value equality.
    #
    # Validation and +declared+ condition evaluation manage its lifecycle via +.track+.
    # Use +.current+ to access the instance for the running request.
    class ParamScopeTracker
      # Fiber-local key used to store the current tracker.
      # Fiber[] (Ruby 3.0+) is used instead of Thread.current[] so that
      # fiber-based servers (e.g. Falcon with async) isolate each request's
      # tracker within its own fiber rather than sharing state across all
      # fibers running on the same thread.
      FIBER_KEY = :grape_param_scope_tracker
      EMPTY_PARAMS = [].freeze

      def self.track(endpoint = nil, helpers = nil)
        previous = Fiber[FIBER_KEY]
        tracker = new(endpoint, helpers)
        Fiber[FIBER_KEY] = tracker
        yield
      ensure
        Fiber[FIBER_KEY] = previous
        tracker&.release_endpoint
      end

      def self.current
        Fiber[FIBER_KEY]
      end

      # The running request's index of each Array scope, or nil outside of
      # +.track+. A loop over an Array's elements stores into it directly:
      # through #store_index, each element cost two more method calls for
      # every validator of the scope.
      def self.current_index_tracker
        current&.index_tracker
      end

      def initialize(endpoint = nil, helpers = nil)
        @endpoint = endpoint
        @helpers = helpers
      end

      def helper_receiver(name)
        @endpoint if @helpers&.public_method_defined?(name)
      end

      # Child fibers inherit the tracker and can outlive validation.
      def release_endpoint
        @endpoint = nil
      end

      def index_tracker
        @index_tracker ||= {}.compare_by_identity
      end

      def store_index(scope, index)
        index_tracker.store(scope, index)
      end

      def index_for(scope)
        index_tracker[scope]
      end

      # Returns qualifying params for +scope+, or EMPTY_PARAMS if none were stored.
      # Note: an explicitly stored empty array and "never stored" are treated identically
      # by callers (both yield a blank result that falls through to the parent params).
      def qualifying_params(scope)
        qualifying_params_tracker.fetch(scope, EMPTY_PARAMS)
      end

      def store_qualifying_params(scope, params)
        qualifying_params_tracker.store(scope, params)
      end

      private

      def qualifying_params_tracker
        @qualifying_params_tracker ||= {}.compare_by_identity
      end
    end
  end
end
