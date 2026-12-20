# frozen_string_literal: true

module Grape
  module Exceptions
    class UndeclaredXml < Base
      def initialize
        super(message: compose_message(:undeclared_xml))
      end
    end
  end
end
