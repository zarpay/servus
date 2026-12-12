# frozen_string_literal: true

# =============================================================================
# SufficientGoldGuard — a custom guard, the whole API
# =============================================================================
#
# Features exercised:
#   - Subclassing Servus::Guard
#   - `schema arguments:`, declaring the guard's arguments, each read back
#     through a private reader
#   - `verify`, which returns when the guard passes and calls `decline`, with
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
#     SufficientGoldGuard.enforce!(vault: from_vault, amount: gold_dragons)
#     SufficientGoldGuard.passes?(vault: vault, amount: 1)
#
# `enforce!` ends the running service with the guard's decline, from `call`
# or from any method `call` reaches. `passes?` answers true or false and ends
# nothing. A check that only one service makes is clearer as a plain
# `decline(...) unless ...` in that service.
#
# ---------------------------------------------------------------------------
# Loading
# ---------------------------------------------------------------------------
#
# The guard is named where it is used, so Rails autoloads it from app/guards
# like any other constant.
#
# ---------------------------------------------------------------------------
# Arguments
# ---------------------------------------------------------------------------
#
# A guard declares its arguments as a service does, in an arguments schema.
# Servus builds the guard from it: each property is set from the argument
# given and read back through a private reader, so `verify` says `vault`
# rather than `@vault`. A guard writes no `initialize`.
#
# `enforce!` and `passes?` check the arguments against the schema before the
# guard is built, so a nil vault raises Servus::InvalidArgumentsError rather
# than passing, or declining, by accident.
class SufficientGoldGuard < Servus::Guard
  schema arguments: {
    type: "object",
    required: %w[vault amount],
    properties: {
      vault: { "type" => "object", "description" => "A Vault" },
      amount: { "$ref" => "#/core/$defs/gold_dragons" }
    }
  }

  # A decline always names the full code of a catalog entry. The data fills
  # the entry's message in config/servus/codes/treasury.yml and is checked
  # against its data schema.
  def verify
    return if vault.gold_dragons >= amount

    decline(:"treasury.insufficient_gold", data: { balance: vault.gold_dragons, needed: amount })
  end
end
