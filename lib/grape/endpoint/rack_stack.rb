# frozen_string_literal: true

module Grape
  class Endpoint
    # The Rack app an endpoint's requests go through unless a bare Rack app is
    # mounted at it: the error middleware, the API's own middleware, the
    # versioner and the formatter, around the endpoint itself. Built once, at
    # compile time, from the endpoint's settings.
    module RackStack
      # The innermost app of every endpoint's Rack stack. The endpoint to run
      # comes out of the env, so the app holds no state and one of them serves
      # every stack, rather than one being allocated per endpoint. A module
      # rather than a lambda, which carries the self it was written under and
      # so cannot be frozen all the way down.
      module RunEndpoint
        def self.call(env) = env[Grape::Env::API_ENDPOINT].run
      end
      private_constant :RunEndpoint

      module_function

      # +setting+ is the route's settings copy, as they stood where the route
      # was declared. The middleware and rescue handlers come from +scope+
      # instead, the live settings of the scope it was declared in, so that a
      # +use+, +auth+ or +rescue_from+ reaches every route of its scope,
      # wherever it is declared in it.
      def build(setting, scope:)
        # Read once for the stack: each read merges the stacked content
        # types, or formatters, into a new Hash.
        declared_content_types = setting.content_types
        formatters = setting.formatters
        content_types = served_content_types(setting, declared_content_types, formatters)
        stack = Grape::Middleware::Stack.new
        use_error(stack, setting, scope, content_types)
        stack.concat scope.middleware
        use_versioner(stack, setting, declared_content_types)
        use_formatter(stack, setting, content_types, formatters)

        builder = stack.build
        builder.run RunEndpoint
        builder.to_app
      end

      # ActiveSupport's +to_xml+ loads builder, an optional gem whose absence
      # would raise LoadError on the first XML response. Check it at compile
      # time for the built-in formatter only, since a custom XML formatter can
      # work without it. Without XML among the defaults, +default_format :xml+
      # would answer 406 to every request that asks for no other format.
      def served_content_types(setting, declared, formatters)
        return check_xml_builder(declared, formatters) if declared

        allow_undeclared_xml = Grape.config[:allow_undeclared_xml]
        return Grape::ContentTypes::DEFAULTS if allow_undeclared_xml && xml_renders?(formatters)
        raise(allow_undeclared_xml ? Grape::Exceptions::MissingXmlBuilder : Grape::Exceptions::UndeclaredXml) if setting.default_format == :xml

        Grape::ContentTypes::DEFAULTS_WITHOUT_XML
      end

      def check_xml_builder(declared, formatters)
        raise Grape::Exceptions::MissingXmlBuilder if declared.key?(:xml) && !xml_renders?(formatters)

        declared
      end

      def xml_renders?(formatters)
        !Grape::Formatter.formatter_for(:xml, formatters).equal?(Grape::Formatter::Xml) || Grape::Formatter::Xml.renders?
      end

      def use_error(stack, setting, scope, content_types)
        stack.use Grape::Middleware::Error,
                  format: setting.format,
                  content_types:,
                  default_status: setting.default_error_status,
                  rescue_all: scope.rescue_all?,
                  rescue_grape_exceptions: scope.rescue_grape_exceptions?,
                  default_error_formatter: setting.default_error_formatter,
                  error_formatters: setting.error_formatters,
                  rescue_options: scope.rescue_options,
                  rescue_handlers: scope.rescue_handlers,
                  base_only_rescue_handlers: scope.base_only_rescue_handlers,
                  all_rescue_handler: scope.all_rescue_handler,
                  grape_exceptions_rescue_handler: scope.grape_exceptions_rescue_handler,
                  internal_grape_exceptions_rescue_handler: scope.internal_grape_exceptions_rescue_handler
      end

      def use_formatter(stack, setting, content_types, formatters)
        stack.use Grape::Middleware::Formatter,
                  format: setting.format,
                  default_format: setting.default_format || :txt,
                  content_types:,
                  formatters:,
                  parsers: setting.parsers
      end

      # The versioner for the strategy +version+ declared, when it declared one.
      def use_versioner(stack, setting, content_types)
        versions = setting.version
        return if versions.nil? || versions.empty?

        version_options = setting.version_options
        versioner = Grape::Middleware::Versioner.using(version_options.using)
        options = {
          versions: versions.flatten,
          version_options:,
          prefix: setting.root_prefix,
          mount_path: setting.mount_path
        }
        options[:declared_content_types] = content_types if versioner <= Grape::Middleware::Versioner::Header
        stack.use versioner, options
      end
    end
  end
end
