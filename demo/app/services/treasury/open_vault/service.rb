# frozen_string_literal: true

module Treasury
  module OpenVault
    # =========================================================================
    # Treasury::OpenVault::Service — guards and plain declines, side by side
    # =========================================================================
    #
    # Features exercised:
    #   - Guards shared with other services, enforced from `call`
    #   - A guard enforced from a private method, which ends the service too
    #   - `decline(...) if ...` for the checks only this service makes
    #   - `lazily` with `optional: true`
    #   - `complete` with data built from an optional record
    #
    # -------------------------------------------------------------------------
    # An optional record
    # -------------------------------------------------------------------------
    #
    # A vault may be opened with a sponsor, a house that vouches for the
    # opening balance. Most are opened without one.
    #
    # `optional: true` changes two things about a resolver. A nil argument
    # resolves to nil rather than raising, and a value that finds nothing
    # resolves to nil as well, where a required resolver would raise
    # ActiveRecord::RecordNotFound. So `sponsor` is a House or nil, and the
    # service says what nil means.
    class Service < ApplicationService
      schema(
        arguments: {
          type: "object",
          required: %w[house],
          properties: {
            house: { "description" => "A House or its id" },
            sponsor: { "type" => %w[string null], "description" => "The name of a sponsoring house" },
            opening_balance: { "$ref" => "#/core/$defs/gold_dragons", "default" => 0 }
          }
        },
        result: {
          type: "object",
          required: %w[vault_id gold_dragons sponsored_by],
          properties: {
            vault_id: { "$ref" => "#/core/$defs/record_id" },
            gold_dragons: { "$ref" => "#/core/$defs/gold_dragons" },
            sponsored_by: { "type" => %w[string null] }
          }
        }
      )

      lazily :house, finds: House
      lazily :sponsor, finds: House, by: :name, optional: true

      def call
        Citadel::RecordedSigilGuard.enforce!(house: house)
        LoyalHouseGuard.enforce!(house: house)

        # Rules only this service has are a `decline` each, with a code of
        # their own. No `return` is needed: `decline` ends the service.
        decline(:"treasury.house_attainted", data: { name: house.name }) if house.attainted?
        decline(:"treasury.vault_exists", data: { name: house.name }) if house.vault

        vouch_for_balance! if opening_balance.positive?

        vault = Vault.create!(house: house, gold_dragons: opening_balance)

        complete(vault_id: vault.id, gold_dragons: vault.gold_dragons, sponsored_by: sponsor&.name)
      end

      private

      # An opening balance needs a sponsor who can cover it. The sponsor must
      # be on record and hold a vault, then must hold enough gold. Each of
      # these ends the service from here, a private method: `call` does not
      # check what this returns.
      def vouch_for_balance!
        decline(:"treasury.sponsor_unknown") unless sponsor
        decline(:"treasury.sponsor_without_vault", data: { sponsor: sponsor.name }) unless sponsor.vault
        SponsorCanCoverGuard.enforce!(sponsor: sponsor, amount: opening_balance)
      end
    end
  end
end
