# frozen_string_literal: true

module Proving
  module Services
    module PayTithe
      # =======================================================================
      # Proving::Services::PayTithe::Service — move a tithe to the crown
      # =======================================================================
      #
      # Features exercised:
      #   - A service that writes inside an ActiveRecord transaction
      #   - `failure` before the first write, so there is nothing to undo
      #   - `error!` inside the transaction, which raises and so rolls it back
      #   - An exception inside the transaction (ActiveRecord::RecordInvalid)
      #     that rolls it back and that ApplicationService's `rescue_from`
      #     then turns into a failure, keeping the exception as its cause
      #   - `requires_new: true`, so the rollback holds when a caller runs this
      #     service inside a transaction of its own
      #
      # ---------------------------------------------------------------------------
      # Why the checks come before the transaction
      # ---------------------------------------------------------------------------
      #
      # `failure` is a `throw`, not an exception. Leaving a `transaction` block
      # with one commits the block, as `return` and `break` do. So a condition
      # the service can check up front is checked up front, with `failure`.
      # Anything found once the writes have started raises: `error!`, or the
      # exception ActiveRecord raises itself.
      #
      # ---------------------------------------------------------------------------
      # The payment
      # ---------------------------------------------------------------------------
      #
      #   1. A sealed house vault: failure, nothing written.
      #   2. The crown's vault is credited.
      #   3. The house's vault is debited. Vault validates that its gold never
      #      goes below zero, so a vault that cannot pay raises
      #      ActiveRecord::RecordInvalid: the credit is rolled back, and
      #      ApplicationService answers with `record_invalid`.
      #   4. The crown's vault is re-read under a row lock. Only the Hand seals
      #      it, so finding it sealed now is a broken invariant: `error!`, and
      #      both writes are rolled back.
      #   5. Both sides are written to the ledger.
      class Service < ApplicationService
        schema arguments: {
          type: "object",
          required: %w[vault crown_vault tithe],
          properties: {
            vault: { "type" => %w[integer object], "description" => "The paying Vault, or its id" },
            crown_vault: { "type" => %w[integer object], "description" => "The crown's Vault, or its id" },
            tithe: { "$ref" => "#/core/$defs/gold_dragons", "minimum" => 1 },
            memo: { "type" => "string", "default" => "Tithe to the crown" }
          }
        }

        lazily :vault, finds: Vault
        lazily :crown_vault, finds: Vault

        def call
          decline(:"proving_services.tithe.vault_sealed", data: { house: vault.house.name }) if vault.sealed?

          Vault.transaction(requires_new: true) do
            crown_vault.deposit!(tithe)
            vault.withdraw!(tithe)

            crown_vault.lock!
            error!(:"proving_services.tithe.crown_vault_sealed") if crown_vault.sealed?

            vault.ledger_entries.create!(amount: tithe, direction: "debit", memo: memo)
            crown_vault.ledger_entries.create!(amount: tithe, direction: "credit", memo: memo)
          end

          complete(vault_id: vault.id, paid: tithe, balance: vault.gold_dragons)
        end
      end
    end
  end
end
