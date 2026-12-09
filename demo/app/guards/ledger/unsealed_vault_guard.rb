# frozen_string_literal: true

module Ledger
  # ===========================================================================
  # Ledger::UnsealedVaultGuard — a namespaced guard with nothing but a code
  # ===========================================================================
  #
  # Features exercised:
  #   - A guard inside a module
  #
  # The methods a guard defines are named after the class alone, so this is
  # `enforce_unsealed_vault!`, with no `ledger` in it. The code is written in
  # full: Citadel has a vault_sealed of its own.
  class UnsealedVaultGuard < Servus::Guard
    error :"ledger.vault_sealed"

    def test?
      !vault.sealed?
    end
  end
end
