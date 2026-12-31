# frozen_string_literal: true

module Grape
  class API
    # Remove in 5.0, along with API.override_all_methods!. An API has the
    # recorded DSL methods as its own, which hide one of the same name on its
    # superclass or in a module it extends. In 5.0 it extends RecordedMethods
    # and Ruby can reach each hidden method through +super+.
    module HiddenMethodsWarning
      # By name, the superclasses and modules whose method was warned of.
      WARNED = Hash.new { |warned, name| warned[name] = ObjectSpace::WeakMap.new }
      private_constant :WARNED

      module_function

      # An override that reached Grape through +super+ already runs today.
      # Start after the first recorded method and stop at Grape::API, whose
      # ancestors (including Kernel#format) stay behind RecordedMethods in 5.0.
      def call(api, name)
        # The API or a module it extends can define its own +method+.
        method = Kernel.instance_method(:method).bind_call(api, name)
        method = method.super_method until method.nil? || RecordedMethods.recorded?(method)
        return unless method

        while (method = method.super_method)
          break if Grape::API.singleton_class <= method.owner
          next if RecordedMethods.recorded?(method)

          warn_once(api, name, method.owner)
        end
      end

      def warn_once(api, name, owner)
        warned = WARNED[name]
        return if warned.key?(owner)

        hidden = owner.singleton_class? ? "#{owner.attached_object}.#{name}" : "#{owner}##{name}"
        warning = Grape.deprecator.warn(
          "Grape ignores `#{hidden}` when #{api} calls `#{name}`. Grape 5.0 may call it. " \
          'If it runs without calling `super`, Grape will miss the declaration. ' \
          "Rename it if it is not meant to replace Grape's `#{name}` (see UPGRADING.md).",
          # Past .call, .record_call and the recorded method to the DSL call.
          caller_locations(4)
        )
        # A silenced deprecation returns nil and a raising one never returns.
        warned[owner] = true if warning
      end
    end
  end
end
