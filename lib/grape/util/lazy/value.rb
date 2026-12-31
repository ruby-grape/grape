# frozen_string_literal: true

module Grape
  module Util
    module Lazy
      # A read of a mount-time configuration, taken before there is one to read.
      #
      # A remountable API reads its configuration while its own class body runs,
      # long before anybody mounts it and supplies one:
      #
      #   class Votes < Grape::API
      #     get configuration[:path] do
      #       configuration[:response]
      #     end
      #   end
      #
      #   Root.mount Votes, with: { path: 'votes', response: '10 votes' }
      #
      # +configuration[:path]+ cannot answer 'votes' yet, so it answers with a
      # Value instead: the configuration it was read from, plus the path of keys
      # taken to reach it. Grape records the +get+ step unevaluated and replays
      # it once per mount, where {#evaluate_from} walks that same path through
      # the configuration that mount supplied.
      #
      # Reads chain, so +configuration[:db][:host]+ and
      # +configuration[:hosts][0]+ are Values holding a two-key path.
      class Value < Base
        attr_reader :path

        # @param on_write [#call, nil] called with each {#[]=} on this Value and on the Values {#[]} returns,
        #   as a block for it to run: it sees the configuration before and after the write.
        def initialize(config, path = [], on_write = nil)
          super()
          @config = config
          @path = path
          @on_write = on_write
        end

        # @return [Value] the same read, one key deeper.
        def [](key)
          Value.new(@config, @path + [key], @on_write)
        end

        # Writes back to the configuration this was read from, backing
        # <tt>API.configure { |config| config[:key] = value }</tt>.
        def []=(key, value)
          if @on_write
            @on_write.call { evaluate[key] = value }
          else
            evaluate[key] = value
          end
        end

        # A read has no value where an API is declared, so it cannot be
        # compared or negated there: it is an object, always truthy and equal
        # to nothing, whatever the configuration turns out to hold. Answering
        # would quietly decide <tt>given(configuration[:secure] == true)</tt>
        # and <tt>given(!configuration[:public])</tt> against the declaration,
        # so these raise instead.
        #
        # @raise [Grape::Exceptions::UnevaluatedConfiguration]
        def ==(_other)
          raise Grape::Exceptions::UnevaluatedConfiguration.new(@path, '==')
        end

        # (see #==)
        def !=(_other)
          raise Grape::Exceptions::UnevaluatedConfiguration.new(@path, '!=')
        end

        # (see #==)
        def !
          raise Grape::Exceptions::UnevaluatedConfiguration.new(@path, '!')
        end

        # @return [Object] what this path holds in the configuration it was read
        #   from, or +nil+ where the path leads nowhere - which is every path on
        #   a base instance, whose configuration stays empty until it is mounted.
        def evaluate
          at(@path)
        end

        # @return [Object] what this path holds in +configuration+, the
        #   configuration of the instance being mounted right now.
        def evaluate_from(configuration)
          configuration.at(@path)
        end

        # @return [Boolean] whether +configuration+ holds this path, whatever
        #   the value there, +nil+ included.
        def set_in?(configuration)
          configuration.set?(@path)
        end

        protected

        def set?(keys)
          node = @config
          keys.all? do |key|
            held = node.is_a?(Hash) ? node.key?(key) : node.is_a?(Array) && in_array?(node, key)
            node = node[key] if held
            held
          end
        end

        # An index within the Array, or anything else Array#[] takes, such
        # as a Range, that finds something there.
        def in_array?(array, key)
          key.is_a?(Integer) ? key.between?(-array.size, array.size - 1) : !array[key].nil?
        end

        def at(keys)
          keys.reduce(@config) do |node, key|
            break nil unless node.is_a?(Hash) || node.is_a?(Array)

            node[key]
          end
        end
      end
    end
  end
end
