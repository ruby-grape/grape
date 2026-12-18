# frozen_string_literal: true

module Grape
  class API
    # A parameter type for a path joined onto a directory of the API's
    # choosing, which must stay inside it:
    #
    #   params do
    #     requires :filename, type: Grape::API::RelativePath
    #   end
    #   get 'uploads/:filename' do
    #     File.read(File.join(UPLOADS_DIR, params[:filename]))
    #   end
    #
    # It rejects a path that is absolute, has a +.+ or +..+ segment, or holds
    # a control character, taking a backslash for a separator as well as a
    # slash, as it reads before and after every further percent-decoding. A
    # path it accepts reaches the endpoint as it was sent.
    class RelativePath
      UNSAFE = %r{\A[/\\]|(?:\A|[/\\])\.{1,2}(?:[/\\]|\z)|[[:cntrl:]]}
      private_constant :UNSAFE

      class << self
        # @param value [Object] the parameter as it was sent
        # @return [String, nil, Grape::Validations::Types::InvalidValue] the
        #   value itself, or an InvalidValue when it is not a safe path
        def parse(value)
          return value if value.nil? || parsed?(value)

          Grape::Validations::Types::InvalidValue.new(:relative_path)
        end

        # The check itself, rather than one left to +parse+, so that it still
        # runs when +coerce_with+ takes the place of +parse+.
        #
        # @param value [Object] the parsed value
        # @return [Boolean] whether it is a String that stays inside its directory
        def parsed?(value)
          value.is_a?(String) && stays_inside?(Grape::Util::Scrub.scrub(value))
        end

        private

        # A param is percent-decoded once on its way in, and code that hands it
        # on, in a URL or to another service, can decode it again: +%2e%2e%2f+
        # is then as unsafe as +../+.
        def stays_inside?(path)
          until UNSAFE.match?(path)
            return true unless path.include?('%')

            decoded = Grape::Util::Scrub.scrub(Rack::Utils.unescape_path(path))
            return true if decoded == path

            path = decoded
          end
          false
        end
      end
    end
  end
end
