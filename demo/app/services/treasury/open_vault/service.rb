# frozen_string_literal: true

module Treasury
  module OpenVault
    # =========================================================================
    # Treasury::OpenVault::Service — guards and plain failures, side by side
    # =========================================================================
    #
    # Features exercised:
    #   - Guards shared with other services, enforced from `call`
    #   - A guard enforced from a private method, which ends the service too
    #   - `failure(...) if ...` for the checks only this service makes
    #   - `lazily` with `optional: true`
    #   - `success` with data built from an optional record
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
            opening_balance: { "$ref" => "#/core/$defs/gold_dragons" }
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

      def initialize(house:, sponsor: nil, opening_balance: 0)
        @house = house
        @sponsor = sponsor
        @opening_balance = opening_balance
      end

      def call
        Citadel::RecordedSigilGuard.enforce!(house: house)
        LoyalHouseGuard.enforce!(house: house)

        # Rules only this service has are a `failure` each, with a code of
        # their own. No `return` is needed: `failure` ends the service.
        failure(:"treasury.house_attainted", data: { name: house.name }) if house.attainted?
        failure(:"treasury.vault_exists", data: { name: house.name }) if house.vault

        vouch_for_balance! if @opening_balance.positive?

        vault = Vault.create!(house: house, gold_dragons: @opening_balance)

        success(vault_id: vault.id, gold_dragons: vault.gold_dragons, sponsored_by: sponsor&.name)
      end

      private

      # An opening balance needs a sponsor who can cover it. The sponsor must
      # be on record and hold a vault, then must hold enough gold. Each of
      # these ends the service from here, a private method: `call` does not
      # check what this returns.
      def vouch_for_balance!
        failure(:"treasury.sponsor_unknown") unless sponsor
        failure(:"treasury.sponsor_without_vault", data: { sponsor: sponsor.name }) unless sponsor.vault
        SponsorCanCoverGuard.enforce!(sponsor: sponsor, amount: @opening_balance)
      end
    end
  end
end
