# frozen_string_literal: true

module Grape
  module Util
    class MediaType
      attr_reader :type, :subtype, :vendor, :version, :format

      FORMAT_PATTERN = /[a-z0-9*.-]+(?:\+[a-z0-9*.-]+)*/
      VALID_FORMAT = /\A#{FORMAT_PATTERN}\z/
      EXACT_MEDIA_TYPE = %r{\A[\w.+-]+/[\w.+-]+\z}
      private_constant :FORMAT_PATTERN, :VALID_FORMAT, :EXACT_MEDIA_TYPE

      # based on the HTTP Accept header with the pattern:
      # application/vnd.:vendor-:version+:format
      #
      # Matched against a down-cased media type: they are case-insensitive
      # (RFC 9110 §8.3.1), while a vendor and version are declared in the DSL
      # in the case they will be compared in.
      VENDOR_VERSION_HEADER_REGEX = /\Avnd\.(?<vendor>[a-z0-9.\-_!^]+?)(?:-(?<version>[a-z0-9*.]+))?(?:\+(?<format>#{FORMAT_PATTERN}))?\z/

      # The pattern above cannot tell where a vendor ends and a version begins
      # when either holds a hyphen, so it keeps hyphens out of the version: a
      # dated version such as +2024-06-20+ read as vendor +acme-2024-06+ and
      # version +20+. Nor can it read a version after a dot, as in
      # +vnd.github.v3+json+, since a vendor may hold dots of its own. Given
      # the vendor it is parsed for, the vendor is spelled out, and everything
      # after it and a hyphen or a dot, up to the format, is the version.
      #
      # Keyed by the vendors APIs declare, never by what a client sends, and
      # read through {.vendor_pattern} where a vendor is declared, so that a
      # request reads no shared, mutable state.
      class VendorVersionHeaderRegexCache < Grape::Util::Cache
        def initialize
          super
          @cache = Hash.new do |h, vendor|
            h[vendor] = /\Avnd\.(?<vendor>#{Regexp.escape(vendor)})(?:[-.](?<version>[a-z0-9*.-]+))?(?:\+(?<format>#{FORMAT_PATTERN}))?\z/
          end
        end
      end

      # Immutable, strings included: the header versioner shares one instance
      # per declared media type across every request that sends it, and these
      # strings are what it writes into the env. The arguments are copied
      # rather than frozen, as they are the caller's.
      #
      # A +subtype+ naming a vendor other than the one +vendor_pattern+ is for
      # is parsed as it would be without one.
      def initialize(type:, subtype:, vendor_pattern: nil)
        @type = -type
        @subtype = -subtype
        match = vendor_pattern.match(@subtype) if vendor_pattern
        match ||= VENDOR_VERSION_HEADER_REGEX.match(@subtype)
        if match
          @vendor = match[:vendor].freeze
          @version = match[:version].freeze
          @format = match[:format].freeze
        end
        freeze
      end

      def ==(other)
        self.class == other.class &&
          other.type == type &&
          other.subtype == subtype &&
          other.vendor == vendor &&
          other.version == version &&
          other.format == format
      end
      alias eql? ==

      def hash
        [self.class, type, subtype, vendor, version, format].hash
      end

      class << self
        # The pattern that parses a media type for +vendor+, keeping a hyphen
        # in a version, to be passed as +vendor_pattern:+. Look it up where the
        # vendor is declared, once.
        def vendor_pattern(vendor)
          VendorVersionHeaderRegexCache[vendor]
        end

        def compound_format?(subtype)
          subtype.include?('+') && VALID_FORMAT.match?(subtype)
        end

        def best_quality(header, available_media_types, vendor_pattern: nil)
          parse(best_quality_media_type(header, available_media_types), vendor_pattern:)
        end

        def parse(media_type, vendor_pattern: nil)
          return if media_type.blank?

          type, subtype = media_type.downcase.split('/', 2)
          return if type.blank? || subtype.blank?

          new(type:, subtype:, vendor_pattern:)
        end

        def match?(media_type)
          return false if media_type.blank?

          VENDOR_VERSION_HEADER_REGEX.match?(media_type.downcase.split('/', 2).last)
        end

        # A single concrete type can only match itself. This matters when a
        # request cascades past other versions: Rack would split both the
        # requested type and every offered type on each miss. Leave lists,
        # parameters and wildcards to Rack.
        def best_quality_media_type(header, available_media_types)
          return available_media_types.first if header.blank?

          requested = header.downcase
          return Rack::Utils.best_q_match(requested, available_media_types) unless EXACT_MEDIA_TYPE.match?(requested)

          # Keep the offered type's encoding even when Rack sent a binary header.
          available_media_types.find { |offered| offered == requested }
        end
      end

      private_class_method :best_quality_media_type
    end
  end
end
