# frozen_string_literal: true

module Grape
  module Middleware
    class Base
      include Grape::DSL::Headers

      attr_reader :app, :env, :config

      # @param [Rack Application] app The standard argument for a Rack middleware.
      # @param [Hash] options Options forwarded to the subclass. When the
      #   subclass declares an `Options` Data class, the kwargs are routed
      #   through it and exposed via {#config}; {#options} keeps returning a
      #   frozen Hash representation for back-compat with subclasses that read
      #   `options[:key]`. Otherwise the kwargs are deep-merged with the
      #   subclass's `DEFAULT_OPTIONS` Hash (legacy path) and frozen.
      def initialize(app, **options)
        @app = app
        if (config_class = options_data_class)
          @config = config_class.new(**options)
          @options = nil
        else
          @options = merge_default_options(options).freeze
        end
        @app_response = nil
      end

      # The options as a frozen Hash. A middleware with an +Options+ Data
      # builds it when first asked: Grape's own read {#config}, and every
      # endpoint builds its own middlewares, so building it up front held a
      # copy of each one's config per endpoint that nothing read.
      def options
        @options ||= @config.to_h.freeze
      end

      def call(env)
        dup.call!(env).to_a
      end

      def call!(env)
        @env = env
        before
        begin
          @app_response = @app.call(@env)
        ensure
          after_response = reporting_after_errors { after }
        end

        response = after_response || @app_response
        merge_headers response
        response
      end

      # @abstract
      # Called before the application is called in the middleware lifecycle.
      def before; end

      # @abstract
      # Called after the application is called in the middleware lifecycle.
      # @return [Response, nil] a Rack SPEC response, or nil to keep the application's.
      def after; end

      def rack_request
        @rack_request ||= Rack::Request.new(env)
      end

      def context
        env[Grape::Env::API_ENDPOINT]
      end

      def response
        return @app_response if @app_response.is_a?(Rack::Response)

        @app_response = Rack::Response[*@app_response]
      end

      def query_params
        rack_request.GET
      rescue *Grape::RACK_ERRORS
        raise Grape::Exceptions::RequestError
      end

      private

      # Runs what the middleware does once the app has answered. An error it
      # raises is reported before it goes on: a +rescue_from :all+ handler
      # turns it into a 500 without logging it, so this may be the only trace
      # of it.
      def reporting_after_errors
        yield
      rescue StandardError => e
        warn "caught error of type #{e.class} in after callback inside #{self.class.name} : #{e.message}"
        raise e
      end

      # +response+ is a Rack triplet, unless +after+ or the app handed back a
      # Rack::Response.
      def merge_headers(response)
        return if @_header.nil? || @_header.empty?
        return response.headers.merge!(@_header) if response.is_a?(Rack::Response)

        response[1].merge!(@_header)
      end

      def merge_default_options(options)
        return default_options.deep_merge(options) if respond_to?(:default_options)

        default_options_constant&.deep_merge(options) || options
      end

      # self.class::Options honours middleware inheritance (e.g. Versioner::Path
      # → Versioner::Base) and, unlike const_defined?, never resolves a
      # top-level ::Options on Object. Absent an own/inherited Options class,
      # the lookup raises NameError and we fall back to the legacy path.
      def options_data_class
        self.class::Options
      rescue NameError
        nil
      end

      # Same idea as {#options_data_class} for the legacy DEFAULT_OPTIONS Hash.
      def default_options_constant
        self.class::DEFAULT_OPTIONS
      rescue NameError
        nil
      end

      def try_scrub(obj)
        Grape::Util::Scrub.scrub(obj)
      end
    end
  end
end
