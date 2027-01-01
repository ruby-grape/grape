# frozen_string_literal: true

module Grape
  module Middleware
    class Formatter < Base
      include PrecomputedContentTypes

      Options = Data.define(:content_types, :default_format, :format, :formatters, :parsers) do
        def initialize(content_types: nil, default_format: :txt, format: nil, formatters: nil, parsers: nil)
          super
        end
      end

      ALL_MEDIA_TYPES = '*/*'

      # Rack leaves its own copy of this table unfrozen, in a constant a
      # non-main Ractor may not read (see Grape::Util::Shareable), and every
      # response reads it. A copy of Rack's, frozen, so that Grape neither
      # reaches for Rack's nor has to freeze a constant it does not own.
      STATUS_WITH_NO_ENTITY_BODY = Rack::Utils::STATUS_WITH_NO_ENTITY_BODY.dup.freeze

      # The query param that names the format. See #format_from_query.
      FORMAT_PARAM = 'format'

      # @api private
      # The format an Accept header asks for out of +mime_types+, or nil.
      # Callers scrub the header first.
      #
      # Media types are case-insensitive (RFC 9110 §8.3.1) but the registered
      # ones are spelled in lower case and Rack matches them literally, so an
      # `Accept: TEXT/PLAIN` found nothing and fell through to the default
      # format — the client quietly got something other than what it asked for.
      def self.format_for_accept(accept_header, mime_types)
        return if accept_header.blank? || accept_header == ALL_MEDIA_TYPES

        media_type = Rack::Utils.best_q_match(accept_header.downcase, mime_types.keys)
        mime_types[media_type] if media_type
      end

      # The Accept header an HTTP client sends with every request unless it
      # is told otherwise, for the clients that send a list: axios and
      # Angular's HttpClient, jQuery asked for JSON, and HTTPie. Matching a
      # list against the registered media types costs more than the rest of
      # a small request does.
      COMMON_ACCEPT_HEADERS = [
        'application/json, text/plain, */*',
        'application/json, text/javascript, */*; q=0.01',
        'application/json, */*;q=0.5'
      ].freeze

      # +format_for_accept+ answers from the header and +mime_types+ alone. A
      # client that names the format it wants sends one of those media types as
      # it is registered (+application/json+), and most others send +*/*+,
      # nothing or one of COMMON_ACCEPT_HEADERS, so those answers are worked
      # out once instead of re-running Rack's q-value match on every request.
      # Any other header misses and is negotiated as before; a request never
      # adds a key, so a client cannot grow a table.
      #
      # Shared per +mime_types+, which Grape::ContentTypes already shares per
      # content-type registry: every endpoint builds its own formatter. Keyed
      # by identity: two APIs declaring the same media types in another order
      # have tables that are equal as Hashes, and a header naming several
      # media types is answered by the one declared first.
      class FormatForAcceptCache < Grape::Util::Cache
        def initialize
          super
          @cache = Hash.new do |h, mime_types|
            h[mime_types] = [*mime_types.keys, *COMMON_ACCEPT_HEADERS, ALL_MEDIA_TYPES, nil].to_h do |accept|
              [accept, Formatter.format_for_accept(accept, mime_types)]
            end.freeze
          end.compare_by_identity
        end
      end

      # The request methods that can carry a body worth parsing. See
      # {#body_given?}, which tests the env against this before anything asks
      # for a Rack::Request. QUERY is here because its content *is* the query
      # (RFC 10008, Section 2), not an optional payload.
      BODY_CARRYING_METHODS = [Rack::POST, Rack::PUT, Rack::PATCH, Rack::DELETE, Grape::QUERY].freeze

      # The media types whose bodies Rack parses itself once the params are
      # asked for, so the formatter leaves them alone.
      #
      # Tested against the media type the formatter parses anyway, rather than
      # through Rack's +form_data?+ and +parseable_data?+, which parse
      # CONTENT_TYPE again each. It is the same answer: +form_data?+ also holds
      # for a POST with no media type, but Rack only finds none when
      # CONTENT_TYPE is missing or empty, and a body like that was never left
      # to Rack.
      RACK_PARSED_MEDIA_TYPES = (Rack::Request::FORM_DATA_MEDIA_TYPES + Rack::Request::PARSEABLE_DATA_MEDIA_TYPES).freeze

      # Read off ivars rather than delegated into +config+ on every request:
      # +negotiate_content_type+ asks for +format+ and +default_format+ per
      # request and +fetch_formatter+ for +formatters+, and each delegator cost
      # a Forwardable frame plus a Data reader for a value that was frozen when
      # the middleware was built.
      attr_reader :default_format, :format, :formatters, :parsers

      # The formatter is the only middleware that maps an incoming media type
      # back to a format, so it warms +mime_types+ itself rather than making
      # every content-type-aware middleware build a table none of them read.
      def initialize(app, **options)
        super
        @default_format = config.default_format
        @format = config.format
        @formatters = config.formatters
        @parsers = config.parsers
        @instrumentation = Grape.config[:instrumentation]
        mime_types
        # Only an API that pins no format negotiates one from the Accept header.
        @format_for_accept = FormatForAcceptCache[mime_types] unless format
      end

      # Base#call copies the middleware per request so #before and #after can
      # keep the env and the app's response in ivars. The formatter keeps
      # neither: it passes the env along and answers from the one instance the
      # stack built.
      def call(env)
        call!(env).to_a
      end

      def call!(env)
        negotiated = negotiate_content_type(env)
        read_body_input(env)
        response = @app.call(env)
        reporting_after_errors { format_response(env, response, negotiated) } || response
      end

      # Base's per-request readers look for the request in ivars that only a
      # per-request copy sets, so the one instance the formatter answers from
      # has none to give: +env+ is nil, +response+ raises, and +rack_request+
      # would memoize a request on the instance every request shares.
      private :env, :context, :rack_request, :query_params, :response

      private

      def format_response(env, response, negotiated)
        return unless response

        status, headers, bodies = response

        return [status, headers, []] if STATUS_WITH_NO_ENTITY_BODY.include?(status)

        build_formatted_response(env, status, headers, bodies, negotiated)
      end

      def build_formatted_response(env, status, headers, bodies, negotiated)
        content_type_given = headers.key?(Rack::CONTENT_TYPE)
        ensure_content_type!(env, headers)
        return stream_response(status, headers, bodies) if bodies.is_a?(Grape::ServeStream::StreamResponse)

        bodymap = format_bodies(env, headers, bodies)
        # A formatter that renders a body only as Rack reads it (see
        # Grape::Formatter::Jsonl) hands back a stream, served as +stream+'s is.
        return stream_response(status, headers, bodymap.first) if bodymap.first.is_a?(Grape::ServeStream::StreamResponse)

        # A bare Rack tuple rather than a Rack::Response: +headers+ is already
        # a Rack::Headers, so wrapping only re-normalizes the same keys into a
        # second Headers hash that +Middleware::Base#call+ unwraps again with
        # +to_a+ on the way out.
        # The 204/304 bodies Rack::Response#finish would blank are returned
        # by #format_response, before this point.
        [status, headers, bodymap]
      rescue Grape::Exceptions::InvalidFormatter => e
        fallback = format_as_default(env, status, headers, bodies) if falls_back?(env, negotiated, content_type_given)
        return fallback if fallback

        throw :error, Grape::Exceptions::ErrorResponse.new(status: 500, message: e.message, backtrace: e.backtrace, original_exception: e)
      end

      def format_bodies(env, headers, bodies)
        # Picked by env['api.format']; the Content-Type header only counts when that is unset
        formatter = fetch_formatter(env, headers)
        instrument_format_response(env, formatter) do
          bodies.map { |body| formatter.call(body, env) }
        end
      end

      def stream_response(status, headers, bodies)
        Grape::ServeStream::SendfileResponse.new([], status, headers) do |resp|
          resp.body = bodies.stream
        end
      end

      # A format the client negotiated -- by its Accept header, the path's
      # extension or +?format=+ -- that cannot render the body answers in the
      # default format rather than 500. On an API that pins no format, a
      # browser's Accept header and axios's both negotiate XML, which cannot
      # render a String. The fallback applies only while the format is the
      # client's alone: when the API pins one, or the endpoint set a
      # Content-Type or another format itself, a body that does not fit is the
      # endpoint's error and still answers 500.
      def falls_back?(env, negotiated, content_type_given)
        format.nil? && !content_type_given && env[Grape::Env::API_FORMAT] == negotiated
      end

      # Nil when the default format cannot render the body either.
      def format_as_default(env, status, headers, bodies)
        formatter = Grape::Formatter.formatter_for(default_format, formatters)
        bodymap = bodies.map { |body| formatter.call(body, env) }
        env[Grape::Env::API_FORMAT] = default_format.to_sym
        headers.delete(Rack::CONTENT_TYPE)
        ensure_content_type!(env, headers)
        [status, headers, bodymap]
      rescue Grape::Exceptions::InvalidFormatter
        nil
      end

      # Guards on +listening?+ so that with no subscriber the payload Hash and
      # notification machinery are skipped and the block runs directly (no added
      # allocations); the block is forwarded anonymously. With
      # +Grape.config.instrumentation+ off, +listening?+ isn't asked either.
      def instrument_format_response(env, formatter, &)
        return yield if Grape.ractor?
        return yield unless @instrumentation && ActiveSupport::Notifications.notifier.listening?('format_response.grape')

        ActiveSupport::Notifications.instrument('format_response.grape', formatter:, env:, &)
      end

      def fetch_formatter(env, headers)
        api_format = env.fetch(Grape::Env::API_FORMAT) { mime_types[headers[Rack::CONTENT_TYPE]] }
        Grape::Formatter.formatter_for(api_format, formatters)
      end

      # Set the content type header for the API format if it is not already present.
      #
      # Written into +headers+ rather than returned as a copy, hence the +!+:
      # this runs on every response, and copying the hash costs an allocation
      # per request for a header the caller is about to send anyway.
      #
      # A format with no media type at all (see #media_type_for) leaves the
      # header out: Rack forbids a nil header value.
      #
      # @param headers [Hash] the response headers, mutated in place
      # @return [void]
      def ensure_content_type!(env, headers)
        return if headers[Rack::CONTENT_TYPE]

        content_type = media_type_for(env[Grape::Env::API_FORMAT])
        headers[Rack::CONTENT_TYPE] = content_type if content_type
      end

      def read_body_input(env)
        return unless body_given?(env)

        request = Rack::Request.new(env)
        media_type = request.media_type
        return if RACK_PARSED_MEDIA_TYPES.include?(media_type)

        input = request.body # reads RACK_INPUT
        return if input.nil?

        rewind = input.respond_to?(:rewind)

        input.rewind if rewind
        body = env[Grape::Env::API_REQUEST_INPUT] = input.read
        begin
          read_rack_input(env, body, media_type)
        ensure
          input.rewind if rewind
        end
      end

      def read_rack_input(env, body, media_type)
        return if body.empty?

        parser = Grape::Parser.parser_for body_format(env, media_type), parsers
        return env[Grape::Env::API_REQUEST_BODY] = body unless parser

        begin
          parsed = (env[Grape::Env::API_REQUEST_BODY] = parser.call(body, env))
          merge_form_hash(env, parsed) if parsed.is_a?(Hash)
        rescue ForeignParserError => e
          throw :error, Grape::Exceptions::ErrorResponse.new(status: 400, message: e.message, backtrace: e.backtrace, original_exception: e)
        end
      end

      # A body parsed into a Hash joins the form params Rack::Request reads,
      # as a form body Rack parsed itself would.
      def merge_form_hash(env, parsed)
        if (form_hash = env[Rack::RACK_REQUEST_FORM_HASH])
          form_hash.merge!(parsed)
        else
          env[Rack::RACK_REQUEST_FORM_HASH] = parsed
        end
        env[Rack::RACK_REQUEST_FORM_INPUT] = env[Rack::RACK_INPUT]
      end

      # The format a body of +media_type+ is read as, thrown as an error
      # response when it cannot be read at all.
      def body_format(env, media_type)
        # RFC 10008, Sections 2 and 2.1: a QUERY carries its query in the
        # content, so a request that never says what that content is cannot be
        # interpreted and must fail rather than be read as the default format.
        # Every other method keeps that fallback.
        throw :error, Grape::Exceptions::ErrorResponse.new(status: 400, message: 'The QUERY method requires a content-type.') if media_type.nil? && env[Rack::REQUEST_METHOD] == Grape::QUERY

        fmt = media_type ? mime_types[media_type] : default_format
        throw :error, Grape::Exceptions::ErrorResponse.new(status: 415, message: "The provided content-type '#{media_type}' is not supported.") unless content_type_for(fmt)

        fmt
      end

      # What a parser raises that is not a Grape error, and so is answered as a
      # 400 here. A Grape error goes on to the error middleware as it is. It
      # used to be rescued just to be raised again, and re-raising at request
      # depth cost about 25 µs -- paid by every malformed body, since the
      # built-in parsers report one as InvalidMessageBody.
      module ForeignParserError
        def self.===(exception)
          exception.is_a?(StandardError) && !exception.is_a?(Grape::Exceptions::Base)
        end
      end
      private_constant :ForeignParserError

      # Whether the request carries a body at all, read off the env alone. Every
      # request asks, and the ones answered no -- the GET, HEAD and OPTIONS
      # majority, and a POST or DELETE with nothing in it -- are answered before
      # CONTENT_TYPE is parsed or a Rack::Request is built. The env key is
      # spelled out: on Rack 3, +Rack::CONTENT_LENGTH+ names the response header.
      def body_given?(env)
        return false unless BODY_CARRYING_METHODS.include?(env[Rack::REQUEST_METHOD])

        env['CONTENT_LENGTH'].to_i.positive? || env['HTTP_TRANSFER_ENCODING'] == 'chunked'
      end

      def negotiate_content_type(env)
        fmt = format_from_extension(env) || format_from_query(env) || format || format_from_header(env) || default_format
        return env[Grape::Env::API_FORMAT] = fmt.to_sym if content_type_for(fmt)

        synonym = declared_synonym(fmt)
        return env[Grape::Env::API_FORMAT] = synonym if synonym

        throw :error, Grape::Exceptions::ErrorResponse.new(status: 406, message: "The requested format '#{fmt}' is not supported.")
      end

      # Only the extension is scrubbed, and only once the path turns out to have
      # one: +String#rindex+ takes a byte offset and never raises on an invalid
      # sequence, and a +.+ byte cannot be part of a multi-byte one, so the dot
      # sits at the same place before and after scrubbing. The overwhelming
      # majority of paths carry no extension and now skip the scrub entirely.
      def format_from_extension(env)
        request_path = path_for_extension(env)
        dot_pos = request_path.rindex('.')
        return unless dot_pos

        # A start and a length rather than an endless Range, which is an object
        # of its own built on every call. A length past the end is clamped.
        extension = try_scrub(request_path[dot_pos + 1, request_path.length])
        return extension if content_type_for(extension)

        declared_synonym(extension)
      end

      # The name the API declared +fmt+ under when the request used another
      # one for it (see Grape::ContentTypes::FORMAT_SYNONYMS), or nil.
      def declared_synonym(fmt)
        synonym = Grape::ContentTypes::FORMAT_SYNONYMS[fmt]
        synonym if synonym && content_type_for(synonym)
      end

      # The extension is the tail of the request path, so PATH_INFO answers it
      # on its own whenever there is one: a dot in SCRIPT_NAME is followed by
      # the slash that opens PATH_INFO, and no registered extension holds a
      # slash. Only an empty PATH_INFO needs +Rack::Request#path+ — and with it
      # the String its concatenation allocates. Tested with +empty?+ rather
      # than +blank?+: the path is not scrubbed yet, and a regexp match on an
      # invalid byte sequence raises.
      def path_for_extension(env)
        path_info = env[Rack::PATH_INFO]
        return Rack::Request.new(env).path if path_info.nil? || path_info.empty?

        path_info
      end

      # +?format=+ can only be there when there is a query string at all, so
      # the common query-less request skips parsing one.
      #
      # And a query string that spells neither +format+ nor a percent-escape
      # cannot hold that key either: Rack splits the string on +&+ and +=+ and
      # then unescapes each key, and unescaping only ever rewrites +%XX+ (or a
      # +++, which becomes a space). So the parse -- the most expensive thing
      # a request with a query string does, and one the endpoint may never ask
      # for -- is left to whoever reads the params.
      def format_from_query(env)
        query_string = env[Rack::QUERY_STRING]
        return if query_string.nil? || query_string.empty?
        return unless query_string.include?(FORMAT_PARAM) || query_string.include?('%')

        Rack::Request.new(env).GET[FORMAT_PARAM]
      rescue *Grape::RACK_ERRORS
        raise Grape::Exceptions::RequestError
      end

      # The keys are valid strings, which scrubbing leaves alone, so only a
      # miss needs the header scrubbed.
      #
      # A header versioner has already read the format a vendor media type
      # names, the +json+ of +application/vnd.foo-v1+json+, which no
      # registered media type matches. It is taken when the API declares it;
      # one the API does not declare goes on to the Accept header as before.
      def format_from_header(env)
        versioned = env[Grape::Env::API_FORMAT]
        return versioned if versioned && (content_type_for(versioned) || declared_synonym(versioned))

        accept_header = env['HTTP_ACCEPT']
        @format_for_accept.fetch(accept_header) { Formatter.format_for_accept(try_scrub(accept_header), mime_types) }
      end
    end
  end
end
