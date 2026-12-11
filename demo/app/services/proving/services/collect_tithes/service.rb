# frozen_string_literal: true

module Proving
  module Services
    module CollectTithes
      # =======================================================================
      # Proving::Services::CollectTithes::Service — a tithe from every vault
      # =======================================================================
      #
      # Features exercised:
      #   - A service calling another service, once per vault
      #   - A failed response passed through unchanged: the caller sees the
      #     code, kind, message and data PayTithe failed with
      #   - Every call in one transaction, rolled back with
      #     ActiveRecord::Rollback when any of them fails, so the crown takes
      #     all the tithes or none
      #   - `error!` in a called service: Servus::Error passes through this
      #     service untouched (no rescue_from here covers it) and rolls the
      #     transaction back on its way out
      #   - `lazily` over an Array of ids
      #
      # ---------------------------------------------------------------------------
      # Why ActiveRecord::Rollback, and not `failure`
      # ---------------------------------------------------------------------------
      #
      # Returning, or calling `failure`, from inside the transaction block would
      # commit the tithes already paid. Raising ActiveRecord::Rollback undoes
      # them; `transaction` swallows that exception, and the service returns
      # the failed response after the block.
      class Service < ApplicationService
        schema arguments: {
          type: "object",
          required: %w[vaults crown_vault tithe],
          properties: {
            vaults: { "type" => "array", "items" => { "$ref" => "#/core/$defs/record_id" }, "minItems" => 1 },
            crown_vault: { "type" => %w[integer object], "description" => "The crown's Vault, or its id" },
            tithe: { "$ref" => "#/core/$defs/gold_dragons", "minimum" => 1 }
          }
        }

        lazily :vaults, finds: Vault
        lazily :crown_vault, finds: Vault

        def call
          failed = nil

          Vault.transaction do
            vaults.order(:id).each do |vault|
              paid = PayTithe::Service.call(vault: vault, crown_vault: crown_vault, tithe: tithe)
              next if paid.completed?

              failed = paid
              raise ActiveRecord::Rollback
            end
          end
          return failed if failed

          complete(paid: vaults.size, total: vaults.size * tithe, crown_balance: crown_vault.reload.gold_dragons)
        end
      end
    end
  end
end
