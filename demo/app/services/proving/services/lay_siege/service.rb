# frozen_string_literal: true

module Proving
  module Services
    module LaySiege
      # =======================================================================
      # Proving::Services::LaySiege::Service — besiege a castle
      # =======================================================================
      #
      # Features exercised:
      #   - A subclass that replaces its parent's arguments schema: it lists
      #     every argument it takes, `house` included, and no longer takes the
      #     parent's `banners`, `orders` or `season`
      #   - The parent's `lazily :house`, inherited
      #   - `lazily` with `by:` over an Array (`allies`, found by name)
      #   - `lazily` with `optional: true` (`war_chest`, a Vault or its id)
      #   - A property that `$ref`s a shared fragment, with a `default` beside
      #     the `$ref` (`gold_dragons`)
      #   - `failure` with data that fills the catalog's message
      class Service < CampaignService
        schema arguments: {
          type: "object",
          required: %w[house castle],
          properties: {
            house: { "type" => %w[integer object], "description" => "A House, or its id" },
            castle: { "type" => "string", "example" => "Riverrun" },
            allies: { "type" => "array", "items" => { "type" => "string" }, "default" => [] },
            war_chest: { "type" => %w[integer object null], "description" => "A Vault, or its id" },
            gold_dragons: { "$ref" => "#/core/$defs/gold_dragons", "default" => 100 }
          }
        }

        lazily :allies, finds: House, by: :name
        lazily :war_chest, finds: Vault, optional: true

        def call
          if gold_dragons.positive? && war_chest.nil?
            decline(:"proving_services.siege.no_war_chest", data: { castle: castle, gold_dragons: gold_dragons })
          end

          complete(
            house: house.name,
            castle: castle,
            allies: allies.map(&:name).sort,
            war_chest: war_chest&.gold_dragons,
            gold_dragons: gold_dragons
          )
        end
      end
    end
  end
end
