# frozen_string_literal: true

module Treasury
  module OpenVault
    # =========================================================================
    # Treasury::OpenVault::Service — the built-in guards, enforced
    # =========================================================================
    #
    # Features exercised:
    #   - enforce_presence! with more than one value
    #   - enforce_falsey! and enforce_truthy! with a list of attributes
    #   - Custom guards beside the built-in ones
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
            opening_balance: Servus::Schema.ref("core", "$defs", "gold_dragons")
          }
        },
        result: {
          type: "object",
          required: %w[vault_id gold_dragons sponsored_by],
          properties: {
            vault_id: Servus::Schema.ref("core", "$defs", "record_id"),
            gold_dragons: Servus::Schema.ref("core", "$defs", "gold_dragons"),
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
        # One guard, several values: each must be present, and the message
        # names the first that is not.
        enforce_presence!(name: house.name, sigil: house.sigil)
        enforce_loyal_house!(house: house)

        # A list of attributes, all of which must be falsey: the house is not
        # attainted and has no vault yet.
        enforce_falsey!(on: house, check: %i[attainted vault])

        vouch_for_balance! if @opening_balance.positive?

        vault = Vault.create!(house: house, gold_dragons: @opening_balance)

        success(vault_id: vault.id, gold_dragons: vault.gold_dragons, sponsored_by: sponsor&.name)
      end

      private

      # An opening balance needs a sponsor who can cover it. The sponsor must
      # be on record and hold a vault, then must hold enough gold.
      def vouch_for_balance!
        enforce_presence!(sponsor: sponsor)
        enforce_truthy!(on: sponsor, check: %i[persisted? vault])
        enforce_sponsor_can_cover!(sponsor: sponsor, amount: @opening_balance)
      end
    end
  end
end
