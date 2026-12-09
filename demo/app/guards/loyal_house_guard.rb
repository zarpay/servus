# frozen_string_literal: true

# =============================================================================
# LoyalHouseGuard — a guard whose message is translated
# =============================================================================
#
# Features exercised:
#   - A top-level catalog code
#   - A message that lives in the locale file, filled from the error's data
#
# A guard's message comes from its catalog code, as any failure's does. The
# catalog entry for disloyal_house has no message, so the one in
# config/locales/en.yml, under servus.errors.disloyal_house, is used. The
# block gives the error the data that message names.
class LoyalHouseGuard < Servus::Guard
  error :disloyal_house do
    { name: house.name, standing: house.standing }
  end

  def test?
    house.standing == "loyal"
  end
end
