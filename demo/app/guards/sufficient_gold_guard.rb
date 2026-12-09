# frozen_string_literal: true

# =============================================================================
# SufficientGoldGuard — a custom guard, the full DSL
# =============================================================================
#
# Features exercised:
#   - Subclassing Servus::Guard
#   - `error`, naming the catalog code the guard fails with, and a block
#     that gives the error its data
#   - #test?, and arguments read by name
#   - The generated enforce_sufficient_gold! / check_sufficient_gold? pair
#
# ---------------------------------------------------------------------------
# Why this is a guard and not an `if` in the service
# ---------------------------------------------------------------------------
#
# "Does this vault hold enough gold?" is a precondition, not business logic.
# As a guard it is one line in the service:
#
#     enforce_sufficient_gold!(vault: from_vault, amount: @gold_dragons)
#
# and the failure it produces carries a code and a kind all the way to the
# controller, which answers without knowing what a vault is.
#
# ---------------------------------------------------------------------------
# Naming and loading
# ---------------------------------------------------------------------------
#
# `SufficientGoldGuard` drops the `Guard` suffix and underscores to
# `sufficient_gold`. The railtie requires every `*_guard.rb` under
# `config.guards_dir`; a guard outside that path, or without the suffix, never
# defines its methods.
class SufficientGoldGuard < Servus::Guard
  # A failure always names the full code of a catalog entry. The block runs
  # in the guard, so it reads the same arguments #test? does. What it returns
  # is the error's data, which fills the entry's message in
  # config/servus/errors/treasury.yml.
  error :"treasury.insufficient_gold" do
    { balance: vault.gold_dragons, needed: amount }
  end

  # `vault` and `amount` are the arguments given to enforce_sufficient_gold!.
  def test?
    vault.gold_dragons >= amount
  end
end
