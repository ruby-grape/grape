# frozen_string_literal: true

module Grape
  module Util
    # The scope a Grape API is mounted in, as the API sees it: a scope
    # InheritableSetting#nest nests there, the way +namespace+ does. So what
    # the scope registers below the +mount+ reaches the mounted routes, as it
    # reaches a namespace declared there, while its settings stay as they stood
    # at the mount.
    #
    # Remove in 5.0, with the warnings it answers for: +mount+ can then nest a
    # plain InheritableSetting.
    #
    # @example
    #   namespace :admin do
    #     mount Admin::Stats
    #     http_basic { |username, password| ... } # protects Admin::Stats too
    #   end
    # @api private
    class MountScope < InheritableSetting
      # The scope as it stood at the mount, which
      # Endpoint::RegistrationsBelowWarning compares it with.
      public :settled

      # Until 4.2.0 a mount held a point-in-time copy of the scope, the #settled
      # one, so the settings of the mounted routes resolved there rather than
      # live (see Endpoint::SettingsAfterNamespaceWarning). Public, as the
      # scopes of the mounted API ask it.
      def changed_since_settled? = settled.changed_since_settled?

      def live_inheritable(key) = settled.live_inheritable(key)
    end
  end
end
