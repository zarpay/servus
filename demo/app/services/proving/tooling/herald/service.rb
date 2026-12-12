# frozen_string_literal: true

module Proving
  module Tooling
    module Herald
      # =======================================================================
      # Proving::Tooling::Herald::Service — what tooling sees of a call
      # =======================================================================
      #
      # Features exercised:
      #   - A nested call (InspectVault), for the call tree in call.servus
      #   - `emits` of an event in a namespace (ProclamationReadEvent)
      #   - A sensitive argument (`seal_password`), filtered in logs and
      #     notifications by config.log_filter_parameters
      #   - No result schema, so config.require_service_result_schema decides
      #     whether it may complete
      #   - `call_async`, for enqueue.servus
      #
      # A herald reads a proclamation in the square, after a maester has
      # inspected the vault that pays for it.
      class Service < ApplicationService
        schema arguments: {
          type: "object",
          required: %w[vault_id proclamation],
          properties: {
            vault_id: { "$ref" => "#/core/$defs/record_id" },
            proclamation: { "type" => "string", "minLength" => 1 },
            seal_password: { "type" => %w[string null] }
          }
        }

        emits :proclamation_read_event, on: :complete

        def call
          inspection = Proving::Tooling::InspectVault::Service.call(vault: vault_id)
          return inspection if inspection.declined?

          complete(vault_id: vault_id, proclamation: proclamation)
        end
      end
    end
  end
end
