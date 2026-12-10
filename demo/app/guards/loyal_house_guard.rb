# frozen_string_literal: true

# =============================================================================
# LoyalHouseGuard — a guard whose message is translated
# =============================================================================
#
# Features exercised:
#   - A top-level catalog code
#   - A message that lives in the locale file, filled from the failure's data
#   - One guard enforced by one service and checked by another
#
# A guard's message comes from its catalog code, as any failure's does. The
# catalog entry for disloyal_house has no message, so the one in
# config/locales/en.yml, under servus.errors.disloyal_house, is used. The
# data fills it.
#
#     LoyalHouseGuard.enforce!(house: house)   # Ledger::SealVault
#     LoyalHouseGuard.passes?(house: house)     # Citadel::AssessStanding
class LoyalHouseGuard < Servus::Guard
  schema arguments: {
    type: "object",
    required: %w[house],
    properties: {
      house: { "type" => "object", "description" => "A House" }
    }
  }

  def verify
    return if house.standing == "loyal"

    failure(:disloyal_house, data: { name: house.name, standing: house.standing })
  end
end
