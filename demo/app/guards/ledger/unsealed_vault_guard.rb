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
    schema arguments: {
      type: "object",
      required: %w[vault],
      properties: {
        vault: { "type" => "object", "description" => "A Vault" }
      }
    }

    def verify
      decline(:"ledger.vault_sealed") if vault.sealed?
    end
  end
end
