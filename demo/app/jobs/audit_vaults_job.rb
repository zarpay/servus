# frozen_string_literal: true

# =============================================================================
# AuditVaultsJob — announces the balance of every vault
# =============================================================================
#
# Features exercised:
#   - Event.emit: emitting an event from code that is not a service
#
# `VaultAuditedEvent.emit` validates the payload against the event's schema
# and hands it to the bus, as an `emits` declaration does for a service.
class AuditVaultsJob < ApplicationJob
  queue_as :treasury

  def perform
    Vault.find_each do |vault|
      VaultAuditedEvent.emit(vault_id: vault.id, balance: vault.gold_dragons)
    end
  end
end
