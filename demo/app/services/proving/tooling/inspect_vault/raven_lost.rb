# frozen_string_literal: true

module Proving
  module Tooling
    module InspectVault
      # Raised when the raven sent to the Citadel about a vault never returns.
      # It carries the vault's id, so the rescue_from block that turns it into
      # a failure can run a guard on that vault.
      class RavenLost < StandardError
        attr_reader :vault_id

        def initialize(vault_id)
          @vault_id = vault_id
          super("No raven came back about vault #{vault_id}")
        end
      end
    end
  end
end
