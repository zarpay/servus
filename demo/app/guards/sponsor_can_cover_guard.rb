# frozen_string_literal: true

# =============================================================================
# SponsorCanCoverGuard — a translated message, filled from the error's data
# =============================================================================
#
# Features exercised:
#   - A catalog message in the default language, with its Spanish translation
#     in config/locales/es.yml under servus.errors.treasury.sponsor_cannot_cover
#   - `kwargs`, the guard's arguments as a Hash
class SponsorCanCoverGuard < Servus::Guard
  error :"treasury.sponsor_cannot_cover" do
    { sponsor: sponsor.name, amount: kwargs[:amount] }
  end

  # `amount` and `kwargs[:amount]` read the same argument.
  def test?
    sponsor.vault.gold_dragons >= amount
  end
end
