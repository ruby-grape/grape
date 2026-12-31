# frozen_string_literal: true

module Grape
  module Exceptions
    class UnsupportedMediaType < Base
      def initialize(media_type)
        super(message: compose_message(:unsupported_media_type, media_type:), status: 415)
      end
    end
  end
end
