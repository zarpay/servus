# frozen_string_literal: true

module Citadel
  module AssessStanding
    # =========================================================================
    # Citadel::AssessStanding::Service — guards as questions
    # =========================================================================
    #
    # Features exercised:
    #   - `passes?` on three guards, each also enforced by another service
    #   - A result schema that replaces the inherited one
    #   - `logger`, the service's own logger, inside `call`
    #
    # -------------------------------------------------------------------------
    # enforce! and passes?
    # -------------------------------------------------------------------------
    #
    # Every guard has two class methods. `enforce!` ends the service with the
    # guard's decline when it does not pass. `passes?` runs the same `verify`
    # and answers true or false, and the service carries on either way.
    #
    # The questions no guard asks are plain Ruby: a guard is worth writing
    # for a rule that has a decline of its own.
    #
    # An assessment is a report, not a gate: a rebellious house is a finding,
    # not a reason to decline. So this service asks every question and returns
    # the answers.
    class Service < ArchiveService
      # Replaces ArchiveService's result schema. The arguments schema is
      # still the inherited one.
      schema result: {
        type: "object",
        required: %w[house loyal neutral attainted sigil_recorded solvent],
        properties: {
          house: { "type" => "string" },
          loyal: { "type" => "boolean" },
          neutral: { "type" => "boolean" },
          attainted: { "type" => "boolean" },
          sigil_recorded: { "type" => "boolean" },
          solvent: { "type" => "boolean" }
        }
      }

      def call
        # Written with the service's logger, which is the class's own if it
        # has one and Servus's otherwise.
        logger.info("Assessing House #{house.name}")

        complete(
          house: house.name,
          loyal: LoyalHouseGuard.passes?(house: house),
          neutral: house.standing == "neutral",
          attainted: house.attainted?,
          sigil_recorded: Citadel::RecordedSigilGuard.passes?(house: house),
          solvent: solvent?
        )
      end

      private

      # A house with no vault has nothing to be solvent with. The two guards
      # ask whether the vault is unsealed and whether it holds a single dragon.
      def solvent?
        vault = house.vault
        return false unless vault

        Ledger::UnsealedVaultGuard.passes?(vault: vault) && SufficientGoldGuard.passes?(vault: vault, amount: 1)
      end
    end
  end
end
