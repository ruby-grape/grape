# frozen_string_literal: true

module Spec
  module Support
    module Helpers
      def encode_basic_auth(username, password)
        "Basic #{["#{username}:#{password}"].pack('m0')}"
      end
    end
  end
end
