# frozen_string_literal: true

# =============================================================================
# SufficientGoldGuard — a custom guard, the whole API
# =============================================================================
#
# Features exercised:
#   - Subclassing Servus::Guard
#   - `initialize`, taking the guard's arguments by keyword
#   - `verify`, which returns when the guard passes and calls `failure`, with
#     a catalog code and data, when it does not
#   - SufficientGoldGuard.enforce! and SufficientGoldGuard.passes?
#
# ---------------------------------------------------------------------------
# Why this is a guard and not an `if` in the service
# ---------------------------------------------------------------------------
#
# "Does this vault hold enough gold?" is a precondition that more than one
# service asks. As a guard it is one line wherever it is needed:
#
#     SufficientGoldGuard.enforce!(vault: from_vault, amount: @gold_dragons)
#     SufficientGoldGuard.passes?(vault: vault, amount: 1)
#
# `enforce!` ends the running service with the guard's failure, from `call`
# or from any method `call` reaches. `passes?` answers true or false and ends
# nothing. A check that only one service makes is clearer as a plain
# `failure(...) unless ...` in that service.
#
# ---------------------------------------------------------------------------
# Loading
# ---------------------------------------------------------------------------
#
# The guard is named where it is used, so Rails autoloads it from app/guards
# like any other constant.
class SufficientGoldGuard < Servus::Guard
  def initialize(vault:, amount:)
    @vault = vault
    @amount = amount
  end

  # A failure always names the full code of a catalog entry. The data fills
  # the entry's message in config/servus/errors/treasury.yml and is checked
  # against its data schema.
  def verify
    return if @vault.gold_dragons >= @amount

    failure(:"treasury.insufficient_gold", data: { balance: @vault.gold_dragons, needed: @amount })
  end
end
