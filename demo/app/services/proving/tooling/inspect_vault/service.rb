# frozen_string_literal: true

module Proving
  module Tooling
    module InspectVault
      # =======================================================================
      # Proving::Tooling::InspectVault::Service — guards everywhere a service
      # can enforce one
      # =======================================================================
      #
      # Features exercised:
      #   - Guard.enforce! from `call` (SealIntactGuard)
      #   - Guard.enforce! from a private method (PurseWeightGuard)
      #   - Guard.enforce! from a rescue_from block, which keeps the rescued
      #     exception as the decline's cause
      #   - Guard.passes? in `call`, which ends nothing
      #   - `lazily` handing a record to a guard that also takes an id
      #   - A result schema, and a decline schema listing every code the
      #     guards can decline with
      #
      # The Westeros story: a maester inspects a vault before the Small Council
      # trusts its books. The seal must be intact and the purse heavy enough.
      # When asked to, the maester sends a raven to the Citadel; the raven never
      # comes back (RavenLost), and the rescue_from block decides what that
      # means: a broken seal is the real problem if there is one, otherwise the
      # lost raven is.
      class Service < ApplicationService
        schema(
          arguments: {
            type: "object",
            required: %w[vault],
            properties: {
              vault: { "description" => "A Vault or its id" },
              needed: { "type" => "integer", "minimum" => 0, "default" => 0 },
              consult_citadel: { "type" => "boolean", "default" => false }
            }
          },
          result: {
            type: "object",
            required: %w[vault_id gold_dragons maester_on_leave],
            properties: {
              vault_id: { "$ref" => "#/core/$defs/record_id" },
              gold_dragons: { "type" => "integer" },
              maester_on_leave: { "type" => "boolean" }
            }
          },
          # Every code this service can decline with, the guards' included. A
          # guard's decline is checked against this as the service's own is.
          decline: {
            type: "object",
            properties: {
              code: {
                "enum" => %w[
                  proving.tooling.seal_broken
                  proving.tooling.purse_too_light
                  proving.tooling.raven_lost
                  record_not_found
                ]
              }
            }
          }
        )

        lazily :vault, finds: Vault

        # A block that enforces a guard. The block does not see the service,
        # only the exception, so the guard is given the vault's id the
        # exception carries. When the seal is broken the guard's decline is
        # the response, and the RavenLost exception is its cause.
        rescue_from RavenLost do |exception|
          Proving::Tooling::SealIntactGuard.enforce!(vault: exception.vault_id)

          decline(:"proving.tooling.raven_lost")
        end

        def call
          raise RavenLost, vault.id if consult_citadel

          # From `call`: a broken seal ends the service here.
          Proving::Tooling::SealIntactGuard.enforce!(vault: vault)

          weigh_purse!

          complete(
            vault_id: vault.id,
            gold_dragons: vault.gold_dragons,
            maester_on_leave: Proving::Tooling::MaestersLeaveGuard.passes?
          )
        end

        private

        # From a private method: nothing checks what this returns, because a
        # declined guard ends the service from here.
        def weigh_purse!
          Proving::Tooling::PurseWeightGuard.enforce!(held: vault.gold_dragons, needed: needed)
        end
      end
    end
  end
end
