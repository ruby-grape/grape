# frozen_string_literal: true

module Grape
  class Endpoint
    # Remove in 5.0, when XML leaves the default content types. Until then an
    # API that declares none serves XML first, which the +*/*+ of a browser or
    # of axios picks (see Grape.config.allow_undeclared_xml).
    module UndeclaredXmlWarning
      module_function

      # +setting+ is the route's settings copy. +format+ declares a content
      # type too, and is asked first because reading the content types merges
      # them into a new Hash for every route.
      def call(api:, setting:)
        return if @warned || !Grape.config[:allow_undeclared_xml] || setting.format || setting.content_types
        return unless RackStack.xml_renders?(setting.formatters)

        # Remembered only if it was emitted: +warn+ returns nil when silenced
        # and can raise.
        @warned = Grape.deprecator.warn(
          "#{api} declares no content types, so browsers and axios can receive XML by default. " \
          'Grape 5.0 drops XML from the default content types. To keep serving XML, declare it explicitly. ' \
          'To use the new defaults now, set Grape.config.allow_undeclared_xml = false (see UPGRADING.md).'
        )
      end
    end
  end
end
