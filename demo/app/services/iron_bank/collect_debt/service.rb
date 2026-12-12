# frozen_string_literal: true

module IronBank
  module CollectDebt
    # =========================================================================
    # IronBank::CollectDebt::Service — one service made of two others
    # =========================================================================
    #
    # Features exercised:
    #   - Calling other services and checking each response
    #   - A decline from an inner service becoming this service's decline
    #   - A full code in a nested group: :"iron_bank.loans.defaulted"
    #   - A message the catalog and I18n both supply, where I18n wins
    #
    # -------------------------------------------------------------------------
    # Composing services
    # -------------------------------------------------------------------------
    #
    # Collecting a debt is a transfer followed by a ledger entry. Both already
    # exist as services, so this one calls them in order and checks each
    # response. A declined response is returned as it is, so it becomes this
    # service's own: a debtor without the gold declines here with
    # treasury.insufficient_gold, the transfer's code, untouched.
    class Service < ApplicationService
      schema(
        arguments: {
          type: "object",
          required: %w[debtor_vault bank_vault_id amount],
          properties: {
            debtor_vault: { "description" => "A Vault or its id" },
            bank_vault_id: { "$ref" => "#/core/$defs/record_id" },
            amount: { "$ref" => "#/core/$defs/gold_dragons", "minimum" => 1 }
          }
        },
        result: {
          type: "object",
          required: %w[collected entry_id],
          properties: {
            collected: { "$ref" => "#/core/$defs/gold_dragons" },
            entry_id: { "$ref" => "#/core/$defs/record_id" }
          }
        }
      )

      lazily :debtor_vault, finds: Vault

      def call
        decline(:"iron_bank.loans.defaulted", data: { house: debtor_vault.house.name }) if debtor_vault.gold_dragons.zero?

        transfer = take_the_gold
        return transfer unless transfer.completed?

        recorded = record(transfer.data)
        return recorded unless recorded.completed?

        complete(collected: amount, entry_id: recorded.data.entry.id)
      end

      private

      def take_the_gold
        Treasury::TransferGold::Service.call(
          from_vault_id: debtor_vault.id, to_vault_id: bank_vault_id, gold_dragons: amount
        )
      end

      def record(transfer)
        Ledger::RecordEntry::Service.call(
          vault: debtor_vault, direction: "debit", amount: transfer.transferred, memo: "Debt to the Iron Bank"
        )
      end
    end
  end
end
