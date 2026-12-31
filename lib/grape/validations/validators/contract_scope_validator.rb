# frozen_string_literal: true

module Grape
  module Validations
    module Validators
      class ContractScopeValidator
        extend Grape::Util::FreezeOnNew

        attr_reader :schema

        def initialize(schema:)
          @schema = schema
        end

        # Validates a given request.
        # @param request [Grape::Request] the request currently being handled
        # @raise [Grape::Exceptions::ValidationArrayErrors] if validation failed
        # @return [void]
        def validate(request)
          res = schema.call(request.params)

          if res.success?
            request.params.deep_merge!(res.to_h)
            return
          end

          raise Grape::Exceptions::ValidationArrayErrors.new(build_errors_from_messages(res.errors.messages))
        end

        def fail_fast?
          false
        end

        private

        def build_errors_from_messages(messages)
          messages.map do |message|
            first, *rest = message.path
            full_name = rest.empty? ? first.to_s : "#{first}[#{rest.join('][')}]"
            Grape::Exceptions::Validation.new(params: full_name, message: message.text)
          end
        end
      end
    end
  end
end
