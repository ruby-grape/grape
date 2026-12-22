# frozen_string_literal: true

module Grape
  module Exceptions
    # Raised when an API is configured after a Grape::API::Instance mounted it
    # (see Grape::API.configure). That Instance keeps the API as it was when
    # mounted, and has no setup recorded to rebuild it from, so it would go on
    # serving the API without what the write changed, such as an access control.
    #
    # Not a Grape::Exceptions::Base, which Grape renders to the client: this
    # one names the application's classes, and is for whoever sets it up.
    class ConfigureAfterInstanceMount < StandardError
      # @param api [Class] the API whose configuration is written.
      # @param mounted [Class] what the Instance mounted: +api+, a subclass of it, or an API mounting it.
      # @param mounting [Class] the Grape::API::Instance.
      def initialize(api, mounted, mounting)
        super(
          "#{mounting} inherits Grape::API::Instance, which mounted #{mounted} before the configuration of #{api} was written. " \
          "It keeps #{mounted} as it was mounted and cannot rebuild it, so it would go on serving it without what this write changes, such as an access control. " \
          "Write the configuration of #{api} before #{mounting} mounts #{mounted}, or inherit #{mounting} from Grape::API, which rebuilds its mounts."
        )
      end
    end
  end
end
