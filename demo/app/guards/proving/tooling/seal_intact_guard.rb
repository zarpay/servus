# frozen_string_literal: true

module Proving
  module Tooling
    # =========================================================================
    # Proving::Tooling::SealIntactGuard — a guard that takes a record or its id
    # =========================================================================
    #
    # Features exercised:
    #   - A guard in a two-level namespace, autoloaded from app/guards
    #   - An argument that may be a Vault or a Vault's id, resolved by a
    #     reader the guard writes itself, the way `lazily` does for a service
    #   - A failure whose data the catalog entry's data schema checks
    #
    # -------------------------------------------------------------------------
    # Record or id
    # -------------------------------------------------------------------------
    #
    # `lazily` is a service macro; guards do not have it. A guard that wants
    # the same convenience writes the reader itself. Servus builds a reader
    # for each argument only when the guard has not written one, so the
    # `vault` method below is the one `verify` calls, and `@vault` holds
    # whatever the caller passed.
    #
    # The schema has no `type` for `vault`: a record and an integer are both
    # fine. A missing or nil vault still raises Servus::InvalidArgumentsError,
    # because the property is required and has no `null` in its type list.
    class SealIntactGuard < Servus::Guard
      schema arguments: {
        type: "object",
        required: %w[vault],
        properties: {
          vault: { "type" => %w[object integer], "description" => "A Vault or its id" }
        }
      }

      def verify
        return unless vault.sealed?

        failure(:"proving.tooling.seal_broken", data: { vault_id: vault.id })
      end

      private

      # Finds the vault once, from the record or the id it was given. A
      # missing id raises ActiveRecord::RecordNotFound, which the service's
      # rescue_from turns into :record_not_found.
      def vault
        @resolved_vault ||= @vault.is_a?(Vault) ? @vault : Vault.find(@vault)
      end
    end
  end
end
