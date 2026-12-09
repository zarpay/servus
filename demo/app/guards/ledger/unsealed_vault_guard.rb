# frozen_string_literal: true

module Ledger
  # ===========================================================================
  # Ledger::UnsealedVaultGuard — a namespaced guard with nothing but a code
  # ===========================================================================
  #
  # Features exercised:
  #   - A guard inside a module
  #   - `error` with a short code, found from the guard's namespace
  #   - A guard with no `message`, which takes its catalog entry's
  #
  # The methods a guard defines are named after the class alone, so this is
  # `enforce_unsealed_vault!`, with no `ledger` in it.
  #
  # :vault_sealed is short for ledger.vault_sealed because the guard lives in
  # Ledger. Citadel has a vault_sealed of its own, which a guard in Citadel
  # would get instead.
  class UnsealedVaultGuard < Servus::Guard
    error :vault_sealed

    def test?
      !vault.sealed?
    end
  end
end
