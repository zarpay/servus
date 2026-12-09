# frozen_string_literal: true

module Citadel
  module AssessStanding
    # =========================================================================
    # Citadel::AssessStanding::Service — guards as questions
    # =========================================================================
    #
    # Features exercised:
    #   - Every `check_*?` predicate: presence, truthy, falsey, state and two
    #     custom guards
    #   - StateGuard with a single expected value
    #   - A result schema that replaces the inherited one
    #   - `logger`, the service's own logger, inside `call`
    #
    # -------------------------------------------------------------------------
    # enforce_*! and check_*?
    # -------------------------------------------------------------------------
    #
    # Every guard defines two methods. `enforce_x!` ends the service with a
    # failure when the guard does not pass. `check_x?` runs the same test and
    # answers true or false, and the service carries on either way.
    #
    # An assessment is a report, not a gate: a rebellious house is a finding,
    # not a reason to fail. So this service asks every question and returns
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

        success(
          house: house.name,
          loyal: check_loyal_house?(house: house),
          neutral: check_state?(on: house, check: :standing, is: "neutral"),
          attainted: check_truthy?(on: house, check: :attainted),
          sigil_recorded: check_presence?(sigil: house.sigil),
          solvent: solvent?
        )
      end

      private

      # A house with no vault has nothing to be solvent with. `check_falsey?`
      # asks whether the vault is unsealed; `check_sufficient_gold?` whether
      # it holds a single dragon.
      def solvent?
        vault = house.vault
        return false unless vault

        check_falsey?(on: vault, check: :sealed) && check_sufficient_gold?(vault: vault, amount: 1)
      end
    end
  end
end
