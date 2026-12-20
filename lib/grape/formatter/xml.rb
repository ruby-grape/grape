# frozen_string_literal: true

module Grape
  module Formatter
    class Xml < Base
      def self.call(object, _env)
        load_support
        return object.to_xml if object.respond_to?(:to_xml)

        raise Grape::Exceptions::InvalidFormatter.new(object.class, 'xml')
      end

      # Loads ActiveSupport's Hash and Array conversions, which give them the
      # +to_xml+ Grape's XML formatter and error formatter call, so an
      # application that renders no XML never loads them. Both formatters load
      # them before rendering: a format chosen at request time, through
      # +env['api.format']+ or a format mapped to them, reaches them in an API
      # that declares no XML. The formatter and error middleware of an API
      # that may render XML load them when they are built, so that its first
      # response does not. Remembered, since every endpoint builds its own and
      # every XML response asks.
      def self.load_support
        return if @support_loaded

        require 'active_support/core_ext/array/conversions'
        require 'active_support/core_ext/hash/conversions'
        @support_loaded = true
      end

      # Whether ActiveSupport's +to_xml+ can run. It renders with the builder
      # gem, which neither ActiveSupport nor Grape depends on, so an app has
      # it only when its Gemfile or Rails brings it. Asked when an API
      # compiles: the gem, when it is there, is loaded then rather than by the
      # first XML response. A miss is remembered, because a failed +require+
      # searches the whole load path again, about 110 µs each time.
      def self.renders?
        return true if defined?(::Builder::XmlMarkup)
        return false if @builder_missing

        require 'builder'
        true
      rescue LoadError
        @builder_missing = true
        false
      end
    end
  end
end
