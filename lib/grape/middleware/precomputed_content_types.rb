# frozen_string_literal: true

module Grape
  module Middleware
    # Include in a middleware subclass that needs content-type negotiation.
    # Provides +content_types+ / +mime_types+ / +content_type_for+ /
    # +media_type_for+ / +content_type+ resolved from +config.content_types+ and
    # +config.format+ — so the consuming middleware's +Options+ Data class
    # must declare both fields. Warms those caches on the parent instance
    # at initialization so per-request +dup+s inherit them rather than
    # rebuilding them.
    #
    # +mime_types+ is not warmed here: Formatter is the only middleware that
    # reads it, and it warms it itself. The tables behind +mime_types+ and
    # +content_type_for+ are shared process-wide per content-type registry
    # (see Grape::ContentTypes), so the ivars below memoize a lookup, not a
    # copy.
    #
    # Opt-in: plain +Grape::Middleware::Base+ subclasses that don't need
    # content-type-aware helpers don't pay for them.
    module PrecomputedContentTypes
      # Grape's own media type for each built-in format, under both spellings.
      DEFAULT_CONTENT_TYPES = Grape::ContentTypes.lookup_for(Grape::ContentTypes::DEFAULTS)

      def initialize(app, **options)
        super
        content_types
        content_types_lookup
        load_xml_support
      end

      def content_types
        @content_types ||= Grape::ContentTypes.content_types_for(config.content_types)
      end

      def mime_types
        @mime_types ||= Grape::ContentTypes.mime_types_for(content_types)
      end

      def content_type_for(format)
        content_types_lookup[format]
      end

      # The media type to label a response rendered in +format+ with: the one
      # this API declares for it, or else Grape's own -- +api_format :txt+ in
      # a +format :json+ API renders text/plain. #content_type_for stays nil
      # for a format the API does not declare, since negotiation asks it
      # whether the API supports the format at all.
      def media_type_for(format)
        content_type_for(format) || DEFAULT_CONTENT_TYPES[format]
      end

      def content_type
        media_type_for(env[Grape::Env::API_FORMAT] || config.format) || 'text/html'
      end

      private

      # Loads what XML needs when the middleware is built for an API that may
      # render it, rather than with its first XML response (see
      # Grape::Formatter::Xml.load_support): the formatter and error
      # middleware answer whether it may. A hook rather than an +initialize+
      # of their own, whose keyword splat would allocate a Hash for every
      # endpoint.
      def load_xml_support; end

      def content_types_lookup
        @content_types_lookup ||= Grape::ContentTypes.lookup_for(content_types)
      end
    end
  end
end
