# frozen_string_literal: true

module Grape
  module Validations
    # Module for code related to grape's system for
    # coercion and type validation of incoming request
    # parameters.
    #
    # Grape uses a number of tests and assertions to
    # work out exactly how a parameter should be handled,
    # based on the +type+ and +coerce_with+ options that
    # may be supplied to {Grape::DSL::Parameters#requires}
    # and {Grape::DSL::Parameters#optional}. The main
    # entry point for this process is {Types.build_coercer}.
    module Types
      module_function

      PRIMITIVES = [
        # Numerical
        Integer,
        Float,
        BigDecimal,
        Numeric,

        # Date/time
        Date,
        DateTime,
        Time,

        # Misc
        Grape::API::Boolean,
        String,
        Symbol,
        TrueClass,
        FalseClass
      ].freeze

      # Types representing data structures.
      STRUCTURES = [Hash, Array, Set].freeze

      SPECIAL = {
        ::JSON => Json,
        [JSON].freeze => JsonArray,
        ::File => File,
        Rack::Multipart::UploadedFile => File
      }.freeze

      GROUPS = [Array, Hash, JSON, [JSON].freeze].freeze

      # The methods a type can check its values with, in order of precedence.
      TYPE_CHECK_METHODS = %i[coerced? parsed?].freeze
      private_constant :TYPE_CHECK_METHODS

      # Is the given class a primitive type as recognized by Grape?
      #
      # @param type [Class] type to check
      # @return [Boolean] whether or not the type is known by Grape as a valid
      #   type for a single value
      def primitive?(type)
        PRIMITIVES.include?(type)
      end

      # Is the given class a standard data structure (collection or map)
      # as recognized by Grape?
      #
      # @param type [Class] type to check
      # @return [Boolean] whether or not the type is known by Grape as a valid
      #   data structure type
      def structure?(type)
        STRUCTURES.include?(type)
      end

      # Is the declared type in fact an array of multiple allowed types?
      # For example the declaration +types: [Integer,String]+ will attempt
      # first to coerce given values to integer, but will also accept any
      # other string.
      #
      # @param type [Array<Class>,Set<Class>] type (or type list!) to check
      # @return [Boolean] +true+ if the given value will be treated as
      #   a list of types.
      def multiple?(type)
        array_or_set?(type) && type.size > 1
      end

      # Does Grape provide special coercion and validation
      # routines for the given class? This does not include
      # automatic handling for primitives, structures and
      # otherwise recognized types. See {Types::SPECIAL}.
      #
      # @param type [Class] type to check
      # @return [Boolean] +true+ if special routines are available
      def special?(type)
        SPECIAL.key? type
      end

      # Is the declared type a supported group type?
      # Currently supported group types are Array, Hash, JSON, and Array[JSON]
      #
      # @param type [Array<Class>,Class] type to check
      # @return [Boolean] +true+ if the type is a supported group type
      def group?(type)
        GROUPS.include? type
      end

      def array_or_set?(type)
        type.is_a?(Array) || type.is_a?(Set)
      end

      # A valid custom type must implement a class-level `parse` method, taking
      # one String argument and returning the parsed value in its correct type.
      #
      # @param type [Class] type to check
      # @return [Boolean] whether or not the type can be used as a custom type
      def custom?(type)
        !(primitive?(type) || structure?(type) || multiple?(type)) &&
          type.respond_to?(:parse) && type.method(:parse).arity == 1
      end

      # The check a type declares for its own values. They need not be instances
      # of it, as when its +parse+ returns a String, so ask this before +is_a?+.
      #
      # @param type [Class] type to look at
      # @return [Method, nil] +nil+ for a type that declares none, whose values
      #   are its instances
      def declared_check(type)
        name = TYPE_CHECK_METHODS.detect { |method_name| type.respond_to?(method_name) }
        type.method(name) if name
      end

      # Is the declared type an +Array+ or +Set+ of a {#custom?} or {#special?} type?
      #
      # @param type [Array<Class>,Class] type to check
      # @return [Boolean] true if +type+ is a one-element collection of such a type
      def collection_of_custom?(type)
        array_or_set?(type) && type.length == 1 && (custom?(type.first) || special?(type.first))
      end

      def map_special(type)
        SPECIAL.fetch(type, type)
      end

      # Chooses the best coercer for the given type. For example, if the type
      # is Integer, it will return a coercer which will be able to coerce a value
      # to the integer.
      #
      # There are a few very special coercers which might be returned.
      #
      # +MultipleTypeCoercer+ is returned for a value that may be one of
      # several types, e.g. +types: [Integer, String]+.
      #
      # +CustomTypeCoercer+ is returned for a +coerce_with+ method or a type
      # with its own +parse+ (see {#custom?}).
      #
      # +CustomTypeCollectionCoercer+ is returned for an array or set of such
      # a type (see {#collection_of_custom?}).
      #
      # There is also a group of custom types implemented by Grape, check
      # +Grape::Validations::Types::SPECIAL+ to get the full list.
      #
      # @param type [Class] the type to which input values should be coerced
      # @param method [Class,#call] the coercion method to use
      # @param strict [Boolean] check the type rather than coerce
      # @return [Object] object to be used
      #   for coercion and type validation
      def build_coercer(type, method: nil, strict: false)
        # no cache since unique
        return create_coercer_instance(type, method, strict) if method.respond_to?(:call)

        CoercerCache[[type, method, strict]]
      end

      def create_coercer_instance(type, method, strict)
        # map_special doesn't recurse into collections — applied only to the top-level type here.
        mapped = map_special(type)

        # Multiply-typed parameters, e.g. types: [Integer, String].
        return MultipleTypeCoercer.new(mapped, method) if multiple?(mapped)

        # User-supplied coercion method, or a custom type with its own #parse.
        return CustomTypeCoercer.new(mapped, method) if method || custom?(mapped)

        # Array/Set of a custom type — CustomTypeCoercer already handles single
        # custom types when an explicit coercion method is supplied.
        return CustomTypeCollectionCoercer.new(map_special(mapped.first), set: mapped.is_a?(Set)) if collection_of_custom?(mapped)

        # Fallback: let dry-types handle primitives, structures, and known specials.
        DryTypeCoercer.coercer_instance_for(mapped, strict:)
      end

      class CoercerCache < Grape::Util::Cache
        def initialize
          super
          @cache = Hash.new do |h, (type, method, strict)|
            h[[type, method, strict]] = Grape::Validations::Types.create_coercer_instance(type, method, strict)
          end
        end
      end
    end
  end
end
