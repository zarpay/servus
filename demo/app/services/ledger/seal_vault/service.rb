# frozen_string_literal: true

module Ledger
  module SealVault
    # =========================================================================
    # Ledger::SealVault::Service — more shapes of guard and resolver
    # =========================================================================
    #
    # Features exercised:
    #   - A namespaced guard with a short code and its catalog entry's message
    #   - A guard with no code, failing with the kind :unprocessable
    #   - A guard with a plain String message
    #   - enforce_state! with a single expected value
    #   - enforce_truthy! with one attribute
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
        enforce_unsealed_vault!(vault: vault)
        enforce_truthy!(on: vault, check: :house)
        enforce_state!(on: vault.house, check: :standing, is: "loyal")
        enforce_recorded_sigil!(house: vault.house)
        enforce_quorum!(witnesses: witnesses, needed: 2)

        vault.update!(sealed: true)

        # Nothing to report: the vault is sealed or the service failed.
        success
      end
    end
  end
end
