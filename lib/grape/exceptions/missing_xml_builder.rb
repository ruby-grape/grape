# frozen_string_literal: true

module Grape
  module Exceptions
    class MissingXmlBuilder < Base
      def initialize
        super(message: compose_message(:missing_xml_builder))
      end
    end
  end
end
