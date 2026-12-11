# frozen_string_literal: true

module Proving
  module Tooling
    module CountCoins
      # =======================================================================
      # Proving::Tooling::CountCoins::Service — a guard inside a stream block
      # =======================================================================
      #
      # Features exercised:
      #   - Guard.enforce! inside a `stream` block, which ends the stream and
      #     leaves the guard's failure on `stream.reason`
      #   - A `stream` schema with no `stream_validation` of its own, so
      #     `config.stream_validation` decides how many values are checked
      #   - A stream service with no result schema
      #
      # The count goes vault by vault. A sealed vault stops the count there:
      # the vaults counted before it have been written, the rest never are.
      class Service < ApplicationService
        schema(
          arguments: {
            type: "object",
            required: %w[vault_ids],
            properties: {
              vault_ids: { "type" => "array", "items" => { "$ref" => "#/core/$defs/record_id" } }
            }
          },
          stream: {
            type: "object",
            required: %w[vault_id gold_dragons],
            properties: {
              vault_id: { "$ref" => "#/core/$defs/record_id" },
              gold_dragons: { "$ref" => "#/core/$defs/gold_dragons" }
            }
          }
        )

        def call
          stream do |out|
            Vault.where(id: vault_ids).order(:id).each do |vault|
              Proving::Tooling::SealIntactGuard.enforce!(vault: vault)

              out << { vault_id: vault.id, gold_dragons: vault.gold_dragons }
            end
          end
        end
      end
    end
  end
end
