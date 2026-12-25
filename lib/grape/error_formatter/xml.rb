# frozen_string_literal: true

module Grape
  module ErrorFormatter
    class Xml < Base
      # Base#wrap_message always hands over a Hash, which ActiveSupport's
      # conversions give +to_xml+ (see Grape::Formatter::Xml.load_support).
      def self.format_structured_message(structured_message)
        Grape::Formatter::Xml.load_support
        structured_message.to_xml(root: :error)
      end
    end
  end
end
