# frozen_string_literal: true

module Ledger
  module SealVault
    # =========================================================================
    # Ledger::SealVault::Service — more shapes of guard and resolver
    # =========================================================================
    #
    # Features exercised:
    #   - A namespaced guard, named in full: Ledger::UnsealedVaultGuard
    #   - A guard with a code and no data, whose message has nothing to fill
    #   - A guard whose data fills its message
    #   - A guard another service only checks (LoyalHouseGuard)
    #   - `lazily` with an Array and `by:`, resolving to a relation by a column
    #   - `success` with no arguments
    #
    # -------------------------------------------------------------------------
    # Why seal a vault
    # -------------------------------------------------------------------------
    #
    # A sealed vault moves no gold and its ledger cannot be read. Sealing one
    # takes witnesses, named rather than numbered because that is how a
    # maester would write them down.
    class Service < ApplicationService
      schema arguments: {
        type: "object",
        required: %w[vault witnesses],
        properties: {
          vault: { "description" => "A Vault or its id" },
          witnesses: {
            "type" => "array",
            "items" => { "type" => "string" },
            "description" => "The names of the witnessing houses"
          }
        }
      }

      lazily :vault, finds: Vault

      # An Array with `by:` resolves to `House.where(name: [...])`. A name
      # that matches nothing is simply absent, which is why the quorum is
      # counted from the houses found and not from the names given.
      lazily :witnesses, finds: House, by: :name

      def initialize(vault:, witnesses:)
        @vault = vault
        @witnesses = witnesses
      end

      def call
        # Each guard ends the service with its failure if it does not pass.
        Ledger::UnsealedVaultGuard.enforce!(vault: vault)
        LoyalHouseGuard.enforce!(house: vault.house)
        Citadel::RecordedSigilGuard.enforce!(house: vault.house)
        QuorumGuard.enforce!(witnesses: witnesses, needed: 2)

        vault.update!(sealed: true)

        # Nothing to report: the vault is sealed or the service failed.
        success
      end
    end
  end
end
