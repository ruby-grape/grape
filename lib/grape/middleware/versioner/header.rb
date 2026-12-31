# frozen_string_literal: true

module Grape
  module Middleware
    module Versioner
      # This middleware sets various version related rack environment variables
      # based on the HTTP Accept header with the pattern:
      # application/vnd.:vendor-:version+:format
      # or, with a dot before the version:
      # application/vnd.:vendor.:version+:format
      #
      # Example: For request header
      #    Accept: application/vnd.mycompany.a-cool-resource-v1+json
      #
      # The following rack env variables are set:
      #
      #    env['api.type']    => 'application'
      #    env['api.subtype'] => 'vnd.mycompany.a-cool-resource-v1+json'
      #    env['api.vendor]   => 'mycompany.a-cool-resource'
      #    env['api.version]  => 'v1'
      #    env['api.format]   => 'json'
      #
      # Accept: application/vnd.mycompany.a-cool-resource.v1+json sets the
      # same vendor and version.
      #
      # If version does not match this route, then a 406 is raised with
      # X-Cascade header to alert Grape::Router to attempt the next matched
      # route.
      class Header < Base
        # Accept headers answered up front besides the declared media types:
        # +*/*+, what curl, Net::HTTP and most HTTP libraries send unless told
        # otherwise, and no Accept header at all.
        COMMON_ACCEPT_HEADERS = ['*/*', nil].freeze
        NO_COMPOUND_FORMATS = {}.freeze

        # A strict API needs a vendor type in the request, even when a
        # wildcard would negotiate one. Apply the same check to a declared
        # type at compile time and to each member of a list at request time.
        module VendorType
          def self.accepted?(mime_type, compound_formats)
            Grape::Util::MediaType.match?(mime_type) && supported_format?(mime_type, compound_formats)
          end

          def self.supported_format?(mime_type, compound_formats)
            mime_type.count('+') < 2 || compound_formats.key?(mime_type.split('+', 2).last.downcase)
          end
        end
        private_constant :VendorType

        # +MediaType.best_quality+ answers from the header and
        # +available_media_types+ alone, and the latter is fixed once the
        # middleware is built. Most requests send one of a handful of headers --
        # a declared media type spelled as declared (+application/vnd.acme-v1+json+)
        # or one of COMMON_ACCEPT_HEADERS -- so their answers are worked out
        # once instead of re-running Rack's q-value match and a parse on every
        # request. Any other header (a q-value list, another casing) is not a
        # key and takes the full path, so a client cannot grow a table.
        #
        # Shared by endpoints offering the same types. Only a strict API
        # supplies +strict_formats+, even when it declares no compound formats.
        class MediaTypeForAcceptCache < Grape::Util::Cache
          def initialize
            super
            @cache = Hash.new do |h, (vendor, available_media_types, strict_formats)|
              declared = available_media_types.map(&:-@).freeze
              vendor_pattern = Grape::Util::MediaType.vendor_pattern(vendor)
              headers = strict_formats ? strict_headers(declared, strict_formats) : [*declared, *COMMON_ACCEPT_HEADERS]
              h[[vendor, declared, strict_formats].freeze] = headers.to_h do |accept|
                [accept, Grape::Util::MediaType.best_quality(accept, declared, vendor_pattern:)]
              end.compact.freeze
            end
          end

          private

          def strict_headers(declared, formats)
            declared.select { |accept| accept.start_with?('application/vnd.') && VendorType.accepted?(accept, formats) }
          end
        end

        # A vendor media type names a version, and its suffix a format, as in
        # +application/vnd.acme-v1+csv+. The version is read only out of a
        # media type whose suffix is recognized, so the versioner recognizes
        # Grape's default formats, which a client may name whatever the API
        # declares, and every format the API declares. Whether the API serves
        # it is the formatter's call. Shared per declared content types, as
        # each endpoint builds its own versioner.
        class RecognizedContentTypesCache < Grape::Util::Cache
          def initialize
            super
            @cache = Hash.new do |h, declared|
              h[declared.dup.freeze] = Grape::ContentTypes::DEFAULTS.merge(declared).freeze
            end
          end
        end

        # A version may also follow the vendor after a dot, as in
        # +application/vnd.github.v3+json+. Each version's media types are
        # offered spelled so too, after every other media type, so that a
        # request without a preference is answered as before. Only an Accept
        # header naming one is matched against them: Rack allocates for each
        # media type it matches a header against, and a request cascading past
        # a version it does not ask for is matched against all of them. Shared
        # per vendor and list, as each endpoint builds its own versioner.
        DotSpelling = Data.define(:pattern, :media_types)

        class DotSpellingCache < Grape::Util::Cache
          def initialize
            super
            @cache = Hash.new do |h, (vendor, media_types)|
              media_types = media_types.map(&:-@).freeze
              h[[vendor, media_types].freeze] = DotSpelling.new(pattern: /vnd\.#{Regexp.escape(vendor)}\./i, media_types:)
            end
          end
        end

        # Each endpoint builds a versioner, but endpoints with the same
        # declared content types can share the mapping from subtype to format.
        class CompoundFormatsCache < Grape::Util::Cache
          def initialize
            super
            @cache = Hash.new do |h, types|
              formats = compound_formats(types)
              h[types.dup.freeze] = formats.empty? ? NO_COMPOUND_FORMATS : formats.freeze
            end
          end

          private

          def compound_formats(types)
            types.each_with_object({}) do |(format, content_types), found|
              Array(content_types).compact.each do |content_type|
                subtype = Grape::ContentTypes.media_type(content_type).downcase.partition('/').last
                found[subtype] = format if !subtype.start_with?('vnd.') && Grape::Util::MediaType.compound_format?(subtype)
              end
            end
          end
        end

        def initialize(app, declared_content_types: nil, content_types: nil, **)
          @compound_formats = declared_content_types ? CompoundFormatsCache[declared_content_types] : NO_COMPOUND_FORMATS
          # Grape's defaults even where the API serves no XML (see
          # Grape.config.allow_undeclared_xml): what the client names is the
          # formatter's call, and the version is read either way.
          content_types ||= declared_content_types ? RecognizedContentTypesCache[declared_content_types] : Grape::ContentTypes::DEFAULTS
          super(app, content_types:, **)
          # The ivars below are read only with a vendor (see #call and #before).
          return unless vendor

          @dot_spelling = DotSpellingCache[[vendor, available_media_types + dot_spellings]]
          strict_formats = @compound_formats if strict
          @media_type_for_accept = MediaTypeForAcceptCache[[vendor, @dot_spelling.media_types, strict_formats]]
          @vendor_pattern = Grape::Util::MediaType.vendor_pattern(vendor)
        end

        # Base#call copies the middleware per request so #before can keep the
        # env and the Accept header it scrubs in ivars. A request whose Accept
        # header the table answers (see MediaTypeForAcceptCache) needs neither.
        # Strict requests still run #before, which a subclass may override.
        def call(env)
          media_type = @media_type_for_accept[env['HTTP_ACCEPT']] if vendor && !strict
          return super unless media_type

          record_media_type(env, media_type)
          app.call(env).to_a
        end

        def before
          return unless vendor

          # A hit on a strict API has already passed the vendor and format
          # checks. A miss still needs those checks before negotiation.
          media_type = @media_type_for_accept[env['HTTP_ACCEPT']] || negotiate_media_type
          return fail! unless media_type

          record_media_type(env, media_type)
        end

        private

        def append_media_types(media_types, base)
          super
          @compound_formats.each_key { |format| media_types << "#{base}+#{format}" }
        end

        def record_media_type(env, media_type)
          env[Grape::Env::API_TYPE] = media_type.type
          env[Grape::Env::API_SUBTYPE] = media_type.subtype
          env[Grape::Env::API_VENDOR] = media_type.vendor
          env[Grape::Env::API_VERSION] = media_type.version
          env[Grape::Env::API_FORMAT] = @compound_formats.fetch(media_type.format, media_type.format)
          env
        end

        def negotiate_media_type
          strict_header_checks!
          Grape::Util::MediaType.best_quality(accept_header, offered_media_types, vendor_pattern: @vendor_pattern)
        end

        # The dot spellings only for a header naming one (see DotSpelling).
        def offered_media_types
          @dot_spelling.pattern.match?(accept_header) ? @dot_spelling.media_types : available_media_types
        end

        def dot_spellings
          media_types = []
          versions&.reverse_each { |version| append_media_types(media_types, "application/vnd.#{vendor}.#{version}") }
          media_types.map!(&:downcase)
        end

        # Scrubbed of any bytes its encoding does not allow: +blank?+,
        # +downcase+ and Rack's q-value parsing all raise on one.
        def accept_header
          @accept_header ||= try_scrub(env['HTTP_ACCEPT'])
        end

        def strict_header_checks!
          return unless strict

          accept_header_check!
          version_and_vendor_check!
        end

        def accept_header_check!
          return if accept_header.present?

          invalid_accept_header!('Accept header must be set.')
        end

        def version_and_vendor_check!
          return if versions.nil? || versions.empty? || version_and_vendor?

          invalid_accept_header!('API vendor or version not found.')
        end

        def q_values_mime_types
          @q_values_mime_types ||= Rack::Utils.q_values(accept_header).map(&:first)
        end

        def version_and_vendor?
          q_values_mime_types.any? { |mime_type| VendorType.accepted?(mime_type, @compound_formats) }
        end

        def invalid_accept_header!(message)
          raise Grape::Exceptions::InvalidAcceptHeader.new(message, error_headers)
        end

        def invalid_version_header!(message)
          raise Grape::Exceptions::InvalidVersionHeader.new(message, error_headers)
        end

        def fail!
          return if env[Grape::Env::GRAPE_ALLOWED_METHODS]

          media_types = q_values_mime_types.map do |mime_type|
            Grape::Util::MediaType.parse(mime_type, vendor_pattern: @vendor_pattern) if VendorType.supported_format?(mime_type, @compound_formats)
          end
          vendor_not_found!(media_types) || version_not_found!(media_types)
        end

        def vendor_not_found!(media_types)
          return unless media_types.all? { |media_type| media_type&.vendor && media_type.vendor != vendor }

          invalid_accept_header!('API vendor not found.')
        end

        # A header can name several vendors: another vendor's media type is no
        # more acceptable here than an unknown version of this one's.
        def version_not_found!(media_types)
          return unless media_types.all? { |media_type| media_type&.vendor && (media_type.vendor != vendor || unknown_version?(media_type.version)) }

          invalid_version_header!('API version not found.')
        end

        def unknown_version?(requested_version)
          requested_version && versions&.none? { |version| version.casecmp?(requested_version) }
        end
      end
    end
  end
end
