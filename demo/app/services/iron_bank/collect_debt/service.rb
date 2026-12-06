# frozen_string_literal: true

module IronBank
  module CollectDebt
    # =========================================================================
    # IronBank::CollectDebt::Service — one service made of two others
    # =========================================================================
    #
    # Features exercised:
    #   - Response#then, chaining service calls
    #   - A failure from an inner service becoming this service's failure
    #   - A dotted code used relatively: :"loans.defaulted"
    #   - A message the catalog and I18n both supply, where I18n wins
    #
    # -------------------------------------------------------------------------
    # Composing with `then`
    # -------------------------------------------------------------------------
    #
    # Collecting a debt is a transfer followed by a ledger entry. Both already
    # exist as services, so this one calls them in order.
    #
    # `then` runs its block with the data of a success and returns the block's
    # response. On a failure it does nothing and returns that failure. So the
    # chain reads top to bottom, each step is given what the last produced,
    # and the first failure falls straight through to be this service's own
    # response: a debtor without the gold fails here with
    # treasury.insufficient_gold, the transfer's code, untouched.
    #
    # The alternative is a `return result if result.failure?` after every
    # call, which is the same thing with more to read.
    #
    # -------------------------------------------------------------------------
    # A relative dotted code
    # -------------------------------------------------------------------------
    #
    # This service is not inside IronBank::Loans, so :defaulted alone would
    # not be found. :"loans.defaulted" is looked up like any short code, from
    # the namespace outwards, and matches at iron_bank.loans.defaulted. The
    # full code would work from anywhere.
    class Service < ApplicationService
      schema(
        arguments: {
          type: "object",
          required: %w[debtor_vault bank_vault_id amount],
          properties: {
            debtor_vault: { "description" => "A Vault or its id" },
            bank_vault_id: Servus::Schema.ref("core", "$defs", "record_id"),
            amount: { "$ref" => "#/core/$defs/gold_dragons", "minimum" => 1 }
          }
        },
        result: {
          type: "object",
          required: %w[collected entry_id],
          properties: {
            collected: Servus::Schema.ref("core", "$defs", "gold_dragons"),
            entry_id: Servus::Schema.ref("core", "$defs", "record_id")
          }
        }
      )

      lazily :debtor_vault, finds: Vault

      def initialize(debtor_vault:, bank_vault_id:, amount:)
        @debtor_vault = debtor_vault
        @bank_vault_id = bank_vault_id
        @amount = amount
      end

      def call
        return failure(:"loans.defaulted", data: { house: debtor_vault.house.name }) if debtor_vault.gold_dragons.zero?

        take_the_gold
          .then { |transfer| record(transfer) }
          .then { |recorded| success(collected: @amount, entry_id: recorded.entry.id) }
      end

      private

      def take_the_gold
        Treasury::TransferGold::Service.call(
          from_vault_id: debtor_vault.id, to_vault_id: @bank_vault_id, gold_dragons: @amount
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
