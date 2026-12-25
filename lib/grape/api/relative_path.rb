# frozen_string_literal: true

module Grape
  class API
    # A parameter type for a path joined onto a directory of the API's
    # choosing, which must stay inside it:
    #
    #   params do
    #     requires :filename, type: Grape::API::RelativePath
    #   end
    #   get :download do
    #     File.read(File.join(UPLOADS_DIR, params[:filename]))
    #   end
    #
    # It rejects a path that is absolute (a drive letter or a URL counts), that
    # starts with +~+, that has a +.+ or +..+ segment, or that holds a control
    # character or bytes that are not UTF-8, taking a backslash for a separator
    # as well as a slash. The path is checked as it reads after up to five more
    # percent-decodings, and rejected if it is still encoded then. A path it
    # accepts reaches the endpoint as it was sent.
    class RelativePath
      UNSAFE = %r{
        \A[/\\~]                          # File.expand_path reads ~ as a home directory
        | \A[a-zA-Z]:                     # a drive letter
        | \A[a-zA-Z][a-zA-Z0-9+.-]*:[/\\] # a URL, but not a name like report:v2.pdf
        | (?:\A|[/\\])\.{1,2}(?:[/\\]|\z)
        | [[:cntrl:]]
      }x
      ENCODED = /%\h\h/
      MAX_DECODINGS = 5
      private_constant :UNSAFE, :ENCODED, :MAX_DECODINGS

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
          value.is_a?(String) && stays_inside?(String.new(value, encoding: Encoding::UTF_8))
        end

        private

        # A param is percent-decoded once on its way in, and a service it is
        # handed on to can decode it again: +%2e%2e%2f+ is then as unsafe as
        # +../+. What is unsafe stays so once decoded, so only the last reading
        # is matched. The decodings are bounded because a path can nest
        # thousands of them, and each reads the whole path.
        #
        # Nothing says what that service makes of bytes that are not UTF-8: a
        # lenient one reads +\xC0\xAE+ as a dot, or drops the +\xFF+ of
        # +.\xFF./+. The encoding a multipart part declares is the client's
        # word, and any bytes are valid in ISO-8859-1, so it isn't asked.
        def stays_inside?(path, decodings = MAX_DECODINGS)
          return false unless path.valid_encoding?
          return !UNSAFE.match?(path) unless ENCODED.match?(path)
          return false if decodings.zero?

          stays_inside?(Rack::Utils.unescape_path(path), decodings - 1)
        end
      end
    end
  end
end
