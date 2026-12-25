# frozen_string_literal: true

module Grape
  # The params an endpoint declares, as +declared+ filters a Hash by them.
  #
  # What +declared+ answers for a param depends on the request only for its
  # value. The key it is filed under -- its name, or the one +as:+ renamed it
  # to -- and the empty value it stands for when it was not passed -- an
  # Array, a Set or a Hash, after its documented type -- are settled by the
  # declaration. Both were worked out again on every call, for every param:
  # the path to the param built to look its new name up, its documented name
  # spelled out to look its type up, that type matched against the ones that
  # have an empty value. They are worked out here once, when the endpoint
  # compiles, as Validations::UndeclaredParams is.
  class DeclaredParams
    extend Grape::Util::FreezeOnNew

    # A declared param: the +name+ it is read by, the +key+ and +string_key+
    # it is filed under, the params declared under it (+children+, nil for a
    # param declared without a block), the +empty_value+ it stands for when
    # it was not passed (nil when its type has none), the +scope+ that
    # declared it, whose +given+ +evaluate_given+ asks about, and whether
    # +declared+ merges it with an earlier declaration filed under its key
    # (+merged+, see Compiler#mark_merged_params).
    Param = Data.define(:name, :key, :string_key, :children, :empty_value, :scope, :merged)

    EMPTY_HASH = {}.freeze
    EMPTY_ARRAY = [].freeze
    EMPTY_SET = Set.new.freeze
    private_constant :EMPTY_HASH, :EMPTY_ARRAY, :EMPTY_SET

    # +all+ are the params of the endpoint and of its namespaces, +own+ the
    # ones of the endpoint's own +params+ block, which is what
    # +include_parent_namespaces: false+ keeps.
    attr_reader :all, :own, :contract_key_maps

    # @param declared_params [Array<Validations::ParamsScope::Attr>] the
    #   endpoint's declared params, its namespaces' included
    # @param own_declared_params [Array<Validations::ParamsScope::Attr>, nil]
    #   the ones its own +params+ block declares, nil when none was
    # @param route_params [Hash] the endpoint's documented params, by full name
    # @param renamed_params [Hash] the names +as:+ gave, by the path of the
    #   param they rename
    # @param contract_key_maps [Array<Dry::Schema::KeyMap>] the keys of the
    #   endpoint's contracts
    def initialize(declared_params:, own_declared_params:, route_params:, renamed_params:, contract_key_maps:)
      compiler = Compiler.new(route_params:, renamed_params:)
      @all = compiler.call(declared_params)
      @own = own_declared_params ? compiler.call(own_declared_params) : EMPTY_ARRAY
      @contract_key_maps = contract_key_maps
    end

    # Works out the Params of ParamsScope::Attrs from what the route documents
    # of them. It holds what only compiling reads, and is dropped once the
    # endpoint has compiled, so none of it stays with the DeclaredParams.
    class Compiler
      def initialize(route_params:, renamed_params:)
        @route_params = route_params
        @renamed_params = renamed_params
        # An endpoint's own params are among all of them, and compile once.
        @compiled = Hash.new { |memo, attr| memo[attr] = compile(attr) }.compare_by_identity
      end

      # @param attrs [Array<Validations::ParamsScope::Attr>]
      # @return [Array<Param>]
      def call(attrs)
        mark_merged_params(attrs.flat_map(&@compiled))
      end

      private

      # The params of a ParamsScope::Attr, whose key is a name, or a Hash of
      # names to the Attrs declared under them. +parent_name+ is the enclosing
      # param as the route documents it (+"a[b]"+) and +parent_path+ the names
      # leading to it (+%w[a b]+), both nil at the root.
      def compile(attr, parent_name = nil, parent_path = nil)
        declared = attr.key
        return [param(declared, attr.scope, parent_name, parent_path)] unless declared.is_a?(Hash)

        declared.map { |name, children| param(name, attr.scope, parent_name, parent_path, children) }
      end

      def param(name, scope, parent_name, parent_path, children = nil)
        path = [*parent_path, name.to_s]
        full_name = parent_name ? "#{parent_name}[#{name}]" : name.to_s
        key = @renamed_params[path] || name
        Param.new(
          name:,
          # A name read from +configuration+ is nil until the API is mounted
          # with one, and an API compiles unmounted too.
          key: key.respond_to?(:to_sym) ? key.to_sym : key,
          string_key: -key.to_s,
          children: children && mark_merged_params(children.flat_map { |child| compile(child, full_name, path) }),
          empty_value: empty_value_for(full_name),
          scope:,
          merged: false
        )
      end

      # Marks each param +declared+ merges with what earlier params in the
      # list filed under its key: the union of what +given+ blocks kept of
      # one param (#1641). A param is marked only when it and every earlier
      # one of its key come from a +given+ block (their scopes are not
      # +independent?+), declare children, and agree on which children have
      # children, all the way down. Every earlier one counts, since with
      # +evaluate_given:+ a nearer +given+ may be skipped, and a child one
      # declaration kept raw would leak its undeclared keys into another's
      # filtered Hash. Any other repeat keeps the last value.
      #
      # A list with nothing to mark is returned as it came in, so it
      # allocates nothing.
      def mark_merged_params(params)
        return params.freeze if params.size < 2

        marked = nil
        index = 0
        while index < params.size
          if mergeable_with_earlier?(params, index)
            marked ||= params.dup
            marked[index] = params[index].with(merged: true)
          end
          index += 1
        end
        (marked || params).freeze
      end

      # +eql?+ on +string_key+ also matches a Symbol name with a String
      # +as:+ rename of it.
      def mergeable_with_earlier?(params, index)
        param = params[index]
        return false unless param.children && !param.scope.independent?

        string_key = param.string_key
        found = false
        earlier_index = index - 1
        while earlier_index >= 0
          earlier = params[earlier_index]
          if earlier.string_key.eql?(string_key)
            return false unless earlier_shapes_agree?(earlier, param)

            found = true
          end
          earlier_index -= 1
        end
        found
      end

      def earlier_shapes_agree?(earlier, param)
        earlier.children && !earlier.scope.independent? && same_shape?(earlier.children, param.children)
      end

      def same_shape?(earlier_children, children)
        child_index = 0
        while child_index < children.size
          return false unless child_agrees_with_earlier?(earlier_children, children[child_index])

          child_index += 1
        end
        true
      end

      def child_agrees_with_earlier?(earlier_children, child)
        earlier_index = 0
        while earlier_index < earlier_children.size
          earlier = earlier_children[earlier_index]
          if earlier.string_key.eql?(child.string_key)
            return false if child.children.nil? != earlier.children.nil?
            return false if child.children && !same_shape?(earlier.children, child.children)
          end
          earlier_index += 1
        end
        true
      end

      # A Hash is only empty when no param is declared under it: one that
      # declares some stands for a Hash of them instead, each nil or empty in
      # turn.
      def empty_value_for(full_name)
        type = documented_type(full_name)
        return unless type
        return EMPTY_HASH if type == 'Hash' && no_child_params?("#{full_name}[")
        return EMPTY_ARRAY if array_type?(type)

        EMPTY_SET if type.start_with?('#<Set', 'Set')
      end

      # Nil for a type that is not spelled as a String, which has no empty
      # value: a +desc+ may document a param of its own with a Class, or with
      # no Hash of details at all.
      def documented_type(full_name)
        details = @route_params[full_name]
        type = details[:type] if details.is_a?(Hash)
        type if type.is_a?(String)
      end

      # +Array+ and +Array[String]+, but not the Array of types a param
      # declared with +types:+ documents.
      def array_type?(type)
        type == 'Array' || (type.start_with?('[') && !type.include?(','))
      end

      def no_child_params?(prefix)
        documented_names.none? { |documented| documented.start_with?(prefix) }
      end

      # Spelled out only once a Hash param asks: a +desc+ documents params
      # under whatever keys it was given, a Symbol or an Integer too.
      def documented_names
        @documented_names ||= @route_params.keys.map(&:to_s)
      end
    end
    private_constant :Compiler
  end
end
