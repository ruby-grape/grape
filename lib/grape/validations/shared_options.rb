# frozen_string_literal: true

module Grape
  module Validations
    # Immutable value object holding the two options every validator reads at
    # construction time: +allow_blank+ and +fail_fast+. Internal to
    # {Validators::Base}, which builds it from the +opts+ Hash so the public
    # 5th-argument contract stays a plain Hash — not part of any wire contract.
    #
    # Defaults mirror the prior +opts.values_at+ behaviour: +allow_blank+ is
    # +nil+ when the declaration didn't supply it (validators treat nil as
    # "not set"), +fail_fast+ defaults to +false+.
    SharedOptions = Data.define(:allow_blank, :fail_fast) do
      def initialize(allow_blank: nil, fail_fast: false)
        super
      end
    end

    class SharedOptions
      # Every validator holds one, and declarations make only a handful of
      # them: each is built once and shared by every validator that gets it.
      def self.for(allow_blank:, fail_fast:)
        Cache[[allow_blank, fail_fast]]
      end

      class Cache < Grape::Util::Cache
        def initialize
          super
          @cache = Hash.new do |h, (allow_blank, fail_fast)|
            h[[allow_blank, fail_fast]] = SharedOptions.new(allow_blank:, fail_fast:)
          end
        end
      end
      private_constant :Cache
    end
  end
end
