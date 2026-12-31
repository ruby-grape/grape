# frozen_string_literal: true

module Grape
  module Formatter
    class Xml < Base
      def self.call(object, _env)
        return object.to_xml if object.respond_to?(:to_xml)

        raise Grape::Exceptions::InvalidFormatter.new(object.class, 'xml')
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
