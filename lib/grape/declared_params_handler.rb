# frozen_string_literal: true

module Grape
  class DeclaredParamsHandler
    def initialize(include_missing: true, evaluate_given: false, stringify: false, contract_key_map: [])
      @include_missing = include_missing
      @evaluate_given = evaluate_given
      @stringify = stringify
      @contract_key_map = contract_key_map
    end

    # @param passed_params [Hash, Array] the params to filter
    # @param declared_params [Array<Grape::DeclaredParams::Param>] the params
    #   to keep of them
    #
    # An element of an Array scope that is not a Hash has no keys to filter,
    # so it is returned as it came in, the way a leaf value is. Validation
    # lets one through wherever nothing in the scope is required of it: an
    # optional scope passes over blank elements, and a scope whose params are
    # all optional checks nothing on an element that is not a Hash. Filtering
    # it anyway meant building an empty copy of it, which raised for +nil+,
    # +false+ and numbers and indexed a String with a Symbol.
    def call(passed_params, declared_params)
      return passed_params unless passed_params.is_a?(Array) || passed_params.respond_to?(:key?)

      res = if passed_params.is_a?(Array)
              passed_params.map { |passed_param| call(passed_param, declared_params) }
            else
              declared_hash(passed_params, declared_params)
            end

      @contract_key_map.each { |key_map| key_map.write(passed_params, res) }

      res
    end

    private

    def declared_hash(passed_params, declared_params)
      declared_params = applicable_declared_params(passed_params, declared_params)
      declared_params.each_with_object(passed_params.class.new) do |declared_param, memo|
        name = declared_param.name
        next unless @include_missing || passed_params.key?(name)

        if declared_param.repeated_key
          file_value(memo, declared_param, passed_params)
          next
        end

        key = @stringify ? declared_param.string_key : declared_param.key
        memo[key] = declared_value(passed_params[name], declared_param, passed_params)
      end
    end

    # The declarations to file at this level: every one, or only those
    # whose +given+ +evaluate_given+ finds met by these passed params.
    def applicable_declared_params(passed_params, declared_params)
      return declared_params unless @evaluate_given

      declared_params.select { |declared_param| declared_param.scope.attr_meets_dependency?(passed_params) }
    end

    # A param an earlier declaration in the same list filed under the same
    # key: filed merged with that value (see #merge_values), or filed plain
    # when the earlier declaration was skipped for this request. Params
    # that repeat no key skip this -- they cannot already be in the memo,
    # whose only entries are this list's earlier filings, and asking costs
    # a key conversion on the indifferent-access hash every param goes
    # through.
    def file_value(memo, declared_param, passed_params)
      key = @stringify ? declared_param.string_key : declared_param.key
      value = declared_value(passed_params[declared_param.name], declared_param, passed_params)
      memo[key] = memo.key?(key) ? merge_values(memo[key], value) : value
    end

    # The same param declared more than once -- under two different +given+
    # blocks, say -- is filed once, with what every declaration kept of it.
    # The later declaration's value replaces the earlier one, except where
    # both are Hashes or Arrays of the same length, which merge.
    def merge_values(first, second)
      return first.merge(second) { |_key, old, new| merge_values(old, new) } if first.is_a?(Hash) && second.is_a?(Hash)
      return merge_arrays(first, second) if first.is_a?(Array) && second.is_a?(Array)

      second
    end

    def merge_arrays(first, second)
      return second unless first.size == second.size

      first.zip(second).map { |old, new| merge_values(old, new) }
    end

    # What a declared param is filed as: its value, or the empty value its
    # type has when that is nil, a fresh one every time since the caller may
    # fill it.
    def declared_value(passed_param, declared_param, passed_params)
      children = declared_param.children
      return declared_children(passed_param || passed_params.class.new, declared_param, children) if children

      passed_param || declared_param.empty_value&.dup || passed_param
    end

    # A param with children is filed as what #call keeps of its value, a Hash
    # of the same class as the params around it when it was not passed.
    #
    # A value that is neither a Hash nor an Array where children are declared
    # -- left unvalidated by a +given+ whose dependency is not met, say -- is
    # returned as it came in, as #call returns an element like it.
    def declared_children(passed_children, declared_param, children)
      has_passed_children = !passed_children.respond_to?(:any?) || passed_children.any?
      (declared_param.empty_value&.dup unless has_passed_children) || call(passed_children, children)
    end
  end
end
