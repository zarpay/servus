# frozen_string_literal: true

module Ledger
  # ===========================================================================
  # Ledger::UnsealedVaultGuard — a namespaced guard with nothing but a code
  # ===========================================================================
  #
  # Features exercised:
  #   - A guard inside a module, called as Ledger::UnsealedVaultGuard.enforce!
  #
  # The code is written in full: Citadel has a vault_sealed of its own.
  class UnsealedVaultGuard < Servus::Guard
    def initialize(vault:)
      @vault = vault
    end

    def verify
      failure(:"ledger.vault_sealed") if @vault.sealed?
    end
  end
end
