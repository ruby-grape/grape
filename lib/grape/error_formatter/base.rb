# frozen_string_literal: true

module Grape
  module ErrorFormatter
    class Base
      class << self
        # Custom error formatters override +call+. The +error+ is a frozen
        # {Grape::Exceptions::ErrorResponse} carrying +status+/+message+/
        # +headers+/+backtrace+/+original_exception+. +env+ is the Rack env
        # (needed by entity-presenter resolution). +include_backtrace+ and
        # +include_original_exception+ are the request-time toggles set by
        # +rescue_from+; the base implementation embeds the corresponding
        # fields in the response body when they are true.
        def call(error:, env: nil, include_backtrace: false, include_original_exception: false)
          wrapped_message = wrap_message(present(error.message, env))
          if wrapped_message.is_a?(Hash)
            wrapped_message[:backtrace] = error.backtrace if include_backtrace && error.backtrace.present?
            wrapped_message[:original_exception] = error.original_exception.inspect if include_original_exception && error.original_exception
          end

          format_structured_message(wrapped_message)
        end

        # The media type of the errors this formatter renders. +nil+, the
        # default, labels them with the request format's, so an error in a
        # JSON API is +application/json+. A formatter whose body has a media
        # type of its own names it here, as {ProblemJson} does.
        def content_type = nil

        def present(message, env)
          # error! accepts a message hash with an optional :with key specifying the entity presenter.
          # Extract it here so the presenter can be resolved and the key is not serialized in the response.
          # See spec/integration/grape_entity/entity_spec.rb for examples.
          with = nil
          payload = message
          if message.is_a?(Hash) && message.key?(:with)
            payload = message.dup
            with = payload.delete(:with)
          end

          presenter = with || env[Grape::Env::API_ENDPOINT].entity_class_for_obj(payload) || failure_presenter(payload, env)
          return payload unless presenter

          embeds = { env: }
          embeds[:version] = env[Grape::Env::API_VERSION] if env.key?(Grape::Env::API_VERSION)
          serializable_representation(presenter.represent(payload, **embeds), presenter)
        end

        def wrap_message(message)
          return message if message.is_a?(Hash)

          { message: }
        end

        def format_structured_message(_structured_message)
          raise NotImplementedError
        end

        private

        # An entity is serialized by itself. One that declares a +root+ is
        # represented by a Hash wrapping it (or a collection of it) instead.
        # Anything else raises, so a broken presenter does not go unnoticed.
        def serializable_representation(representation, presenter)
          return representation.serializable_hash if representation.respond_to?(:serializable_hash)
          return representation.transform_values { |value| serializable_representation_value(value) } if representation.is_a?(Hash)

          raise TypeError, "`#{presenter}` represented the error as `#{representation.class}`, expected an entity or a Hash"
        end

        def serializable_representation_value(value)
          return value.serializable_hash if value.respond_to?(:serializable_hash)
          return value.map(&:serializable_hash) if value.is_a?(Array) && value.all? { |v| v.respond_to?(:serializable_hash) }

          value
        end

        # The entity the route's failure codes name for the status being
        # answered: those entities document a structured error body.
        #
        # A String message has no attributes for one to expose -- presenting
        # it raised, and the failsafe answered 500 in place of the status
        # +error!+ asked for -- so it is left for #wrap_message. And a route's
        # failure presenters are written for the errors the endpoint itself
        # raises: one raised by middleware before the endpoint ran -- it has
        # no request yet -- keeps the shape that middleware gave it rather than
        # being fit to an entity it was not written for.
        def failure_presenter(payload, env)
          return if payload.is_a?(String)

          routing_args = env[Grape::Env::GRAPE_ROUTING_ARGS]
          endpoint = env[Grape::Env::API_ENDPOINT]
          return if routing_args.nil? || !endpoint.request

          presenter_for_status(routing_args[:route_info].failure, endpoint.status)
        end

        # The entity +failure+ names for +status+, among the +[code, message,
        # entity]+ entries a route's failure codes are.
        def presenter_for_status(failure, status)
          found_code = Array(failure).find { |http_code| http_code[0].to_i == status && http_code[2].respond_to?(:represent) }
          found_code[2] if found_code
        end

        def inherited(klass)
          super
          ErrorFormatter.register(klass)
        end
      end
    end
  end
end
