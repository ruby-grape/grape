# frozen_string_literal: true

module Grape
  module Parser
    class Xml < Base
      # A LoadError is the XML backend missing: ActiveSupport::XmlMini parses
      # with REXML, a bundled gem rather than a default one, so an app has it
      # only when its Gemfile names it. Unrescued, it went past every
      # +rescue_from+, which handle StandardError. A server that cannot read
      # XML answers 415, as an API that does not accept XML does.
      def self.call(object, _env)
        ::Grape::Xml.parse(object)
      rescue ::Grape::Xml::ParseError
        # handle XML parsing errors via the rescue handlers or provide error message
        raise Grape::Exceptions::InvalidMessageBody.new('application/xml')
      rescue LoadError
        raise Grape::Exceptions::UnsupportedMediaType.new('application/xml')
      end
    end
  end
end
