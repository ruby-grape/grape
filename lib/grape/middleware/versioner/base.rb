# frozen_string_literal: true

module Grape
  module Middleware
    module Versioner
      class Base < Grape::Middleware::Base
        extend Forwardable
        include Grape::Middleware::PrecomputedContentTypes

        Options = Data.define(
          :content_types, :format, :mount_path, :prefix, :version_options, :versions
        ) do
          def initialize(
            content_types: nil, format: nil, mount_path: nil, prefix: nil,
            version_options: Grape::DSL::VersionOptions.new, versions: nil
          )
            super
          end
        end

        CASCADE_PASS_HEADER = { 'x-cascade' => 'pass' }.freeze

        def self.inherited(klass)
          super
          Versioner.register(klass)
        end

        attr_reader :available_media_types, :error_headers, :versions

        # Read off ivars rather than delegated through +version_options+ into
        # +config+: the versioners ask for +vendor+ or +strict+ on every
        # request, and each read went two Forwardable frames and two Data
        # readers deep for a value fixed when the middleware was built.
        attr_reader :strict, :vendor

        def_delegators :config, :mount_path, :prefix, :version_options
        # Versioner::Param, the only versioner that reads +parameter+ on a
        # request, keeps it in an ivar of its own, and +cascade+ is read once,
        # into +error_headers+. Every versioner copies itself per request, and
        # an ivar it never reads counts toward the 18 that a 160-byte copy
        # embeds.
        def_delegators :version_options, :cascade, :parameter

        def initialize(app, **options)
          super
          @strict = version_options.strict
          # Media types are case-insensitive, and Grape::Util::MediaType parses
          # an Accept header into lowercase; a vendor declared with capitals
          # would otherwise never match one.
          @vendor = version_options.vendor&.downcase
          @versions = config.versions&.map(&:to_s) # making sure versions are strings to ease potential match
          @error_headers = cascade ? CASCADE_PASS_HEADER : {}
          @available_media_types = build_available_media_types
        end

        def potential_version_match?(potential_version)
          versions.nil? || versions.empty? || versions.include?(potential_version)
        end

        def version_not_found!
          throw :error, Grape::Exceptions::ErrorResponse.new(status: 404, message: '404 API Version Not Found', headers: CASCADE_PASS_HEADER)
        end

        private

        def build_available_media_types
          media_types = []
          base_media_type = "application/vnd.#{vendor}"
          versions&.reverse_each { |version| append_media_types(media_types, "#{base_media_type}-#{version}") }
          append_media_types(media_types, base_media_type)
          media_types.concat(content_types.values.flatten)
          # Media types are case-insensitive, and Grape::Util::MediaType matches
          # an Accept header in lowercase; a version or content type declared
          # with capitals would otherwise never match one.
          media_types.map!(&:downcase)
        end

        # +base+ with each content type's extension, then +base+ alone.
        def append_media_types(media_types, base)
          content_types.each_key { |extension| media_types << "#{base}+#{extension}" }
          media_types << base
        end
      end
    end
  end
end
