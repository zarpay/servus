# frozen_string_literal: true

# =============================================================================
# SufficientGoldGuard — a custom guard, the full DSL
# =============================================================================
#
# Features exercised:
#   - Subclassing Servus::Guard
#   - `error`, naming the catalog code the guard fails with
#   - `message` with a data block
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
  # The full code, because this guard is not inside the Treasury namespace. A
  # guard declared as Treasury::SufficientGoldGuard could write
  # :insufficient_gold. Without `error`, a guard fails with the kind
  # :unprocessable and no code.
  error :'treasury.insufficient_gold'

  # %<key>s interpolation, with the data supplied by the block. The block runs
  # in the guard, so it reads the same arguments #test? does. This message
  # wins over the catalog entry's.
  message "Vault holds %<balance>s dragons, needs %<needed>s" do
    { balance: vault.gold_dragons, needed: amount }
  end

  # `vault` and `amount` are the arguments given to enforce_sufficient_gold!.
  #
  # Careful: an argument passed as `false` or `nil` raises NoMethodError when
  # read this way. Guards should take the things they need, not optional flags.
  def test?
    vault.gold_dragons >= amount
  end
end
