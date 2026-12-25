# frozen_string_literal: true

module Grape
  class API
    # Remove in 5.0, along with API.override_all_methods!. An API has the
    # recorded DSL methods as its own, which hide one of the same name on its
    # superclass or in a module it extends. In 5.0 it extends RecordedMethods
    # instead, and the hidden method runs. Unless that one calls +super+, what
    # the API declares is lost then, an access control included.
    module HiddenMethodsWarning
      # By name, the superclasses and modules whose method was warned of.
      WARNED = Hash.new { |warned, name| warned[name] = ObjectSpace::WeakMap.new }
      private_constant :WARNED

      module_function

      # Called as +api+ records a call to +name+ (see API.record_call).
      def call(api, name)
        owner = hidden_method(api, name)&.owner
        return if owner.nil? || WARNED[name].key?(owner)

        WARNED[name][owner] = true
        hidden = owner.singleton_class? ? "#{owner.attached_object}.#{name}" : "#{owner}##{name}"
        Grape.deprecator.warn(
          "Grape ignores `#{hidden}` when #{api} calls `#{name}`. Grape 5.0 will call it, and unless it calls `super`, " \
          "what #{api} declares with `#{name}` will be lost. Rename it if it is not meant to replace Grape's `#{name}` " \
          '(see UPGRADING.md).',
          # Past .record_call and the recorded method, where the API calls it.
          caller_locations(3)
        )
      end

      # What the recorded method that answers +api+ hides: the next one of that
      # name that is not recorded too. An override may come before all of them,
      # and reach the one that answers with +super+. Grape::API and what comes
      # after it, such as Kernel#format, come after RecordedMethods in 5.0 too.
      def hidden_method(api, name)
        method = api.method(name)
        method = method.super_method until method.nil? || RecordedMethods.recorded?(method)
        method = method.super_method while method && RecordedMethods.recorded?(method)
        method unless method.nil? || Grape::API.singleton_class <= method.owner
      end
    end
  end
end
