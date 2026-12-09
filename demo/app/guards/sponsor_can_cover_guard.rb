# frozen_string_literal: true

# =============================================================================
# SponsorCanCoverGuard — a message per locale
# =============================================================================
#
# Features exercised:
#   - `message` given a Hash of locale => template
#   - `kwargs`, the guard's arguments as a Hash
#
# The Hash form keeps the translations beside the guard. The template for the
# current I18n.locale is used, then the :en one, then the first. LoyalHouseGuard
# shows the other way to translate, a Symbol looked up in the locale files.
class SponsorCanCoverGuard < Servus::Guard
  error :'treasury.insufficient_gold'

  message(
    en: "House %<sponsor>s cannot cover an opening balance of %<amount>s dragons",
    es: "La Casa %<sponsor>s no puede cubrir un saldo inicial de %<amount>s dragones"
  ) do
    { sponsor: sponsor.name, amount: kwargs[:amount] }
  end

  # `amount` and `kwargs[:amount]` read the same argument. `kwargs` is the way
  # to reach one that may be nil or false, which the reader form cannot return.
  def test?
    sponsor.vault.gold_dragons >= amount
  end
end
