# frozen_string_literal: true

# =============================================================================
# LoyalHouseGuard — a guard whose message comes from I18n
# =============================================================================
#
# Features exercised:
#   - `message` declared as a Symbol
#   - Interpolation data supplied to a translated message
#   - A top-level catalog code
#
# ---------------------------------------------------------------------------
# String vs Symbol messages
# ---------------------------------------------------------------------------
#
# SufficientGoldGuard passes a String template. A Symbol is looked up under
# the `guards.` I18n scope instead, here `guards.disloyal_house` in
# config/locales/en.yml. Use it when the message reaches an end user and the
# app speaks more than one language.
#
# A guard with no `message` at all takes the message of its catalog code.
class LoyalHouseGuard < Servus::Guard
  error :disloyal_house

  message :disloyal_house do
    { name: house.name, standing: house.standing }
  end

  def test?
    house.standing == "loyal"
  end
end
